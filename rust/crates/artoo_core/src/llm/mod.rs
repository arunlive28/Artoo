//! OpenAI-compatible HTTP + SSE streaming client.
//!
//! Works with OpenAI, Ollama (`/v1`), llama.cpp server, LM Studio, vLLM,
//! OpenRouter, and any endpoint implementing `GET /models` and
//! `POST /chat/completions` with `stream: true`.

use std::collections::BTreeMap;
use std::time::Duration;

use futures_util::StreamExt;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use thiserror::Error;
use tokio_util::sync::CancellationToken;

use crate::storage::ProviderProfile;

#[derive(Debug, Error)]
pub enum LlmError {
    #[error("HTTP error: {0}")]
    Http(#[from] reqwest::Error),
    #[error("API returned HTTP {status}: {body}")]
    ApiStatus { status: u16, body: String },
    #[error("JSON parse error: {0}")]
    Json(#[from] serde_json::Error),
    #[error("Stream idle timeout after {0}s")]
    Timeout(u64),
    #[error("Request cancelled")]
    Cancelled,
}

pub type LlmResult<T> = Result<T, LlmError>;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ChatMessage {
    pub role: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub content: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub tool_calls: Option<Vec<ToolCallPayload>>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub tool_call_id: Option<String>,
    /// Optional data-URL image attachments (`data:image/png;base64,...`)
    /// serialized into OpenAI multimodal content arrays when non-empty.
    #[serde(skip, default)]
    pub image_urls: Vec<String>,
}

impl ChatMessage {
    pub fn to_api_value(&self) -> Value {
        if self.image_urls.is_empty() {
            return serde_json::to_value(self).unwrap_or(Value::Null);
        }
        let mut parts = Vec::new();
        if let Some(ref text) = self.content {
            if !text.is_empty() {
                parts.push(json!({ "type": "text", "text": text }));
            }
        }
        for url in &self.image_urls {
            parts.push(json!({
                "type": "image_url",
                "image_url": { "url": url }
            }));
        }
        let mut obj = json!({
            "role": self.role,
            "content": parts,
        });
        if let Some(ref tc) = self.tool_calls {
            obj["tool_calls"] = serde_json::to_value(tc).unwrap_or(Value::Null);
        }
        if let Some(ref id) = self.tool_call_id {
            obj["tool_call_id"] = Value::String(id.clone());
        }
        obj
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct ToolCallPayload {
    pub id: String,
    #[serde(rename = "type")]
    pub call_type: String,
    pub function: FunctionCallPayload,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct FunctionCallPayload {
    pub name: String,
    pub arguments: String,
}

#[derive(Debug, Clone, Copy, Default, Serialize, Deserialize, PartialEq, Eq)]
pub struct TokenUsage {
    pub prompt_tokens: u32,
    pub completion_tokens: u32,
    pub total_tokens: u32,
}

#[derive(Debug, Clone, Default)]
pub struct StreamResponse {
    pub content: String,
    pub reasoning_content: String,
    pub tool_calls: Vec<ToolCallPayload>,
    pub finish_reason: Option<String>,
    pub usage: Option<TokenUsage>,
}

#[derive(Debug, Clone)]
pub enum StreamChunk {
    ContentDelta(String),
    ReasoningDelta(String),
    ToolCallDelta {
        index: usize,
        id: Option<String>,
        name: Option<String>,
        arguments_delta: Option<String>,
    },
    FinishReason(String),
    Usage(TokenUsage),
    Done,
}

#[derive(Clone)]
pub struct OpenAiClient {
    http: reqwest::Client,
}

impl Default for OpenAiClient {
    fn default() -> Self {
        Self::new()
    }
}

impl OpenAiClient {
    pub fn new() -> Self {
        let http = reqwest::Client::builder()
            .connect_timeout(Duration::from_secs(15))
            .build()
            .expect("failed to build reqwest client");
        Self { http }
    }

    pub async fn list_models(&self, profile: &ProviderProfile) -> LlmResult<Vec<String>> {
        let url = endpoint_url(&profile.base_url, "/models");
        let mut req = self.http.get(&url).timeout(Duration::from_secs(20));
        if !profile.api_key.trim().is_empty() {
            req = req.bearer_auth(profile.api_key.trim());
        }
        let resp = req.send().await?;
        let status = resp.status();
        let body = resp.text().await?;
        if !status.is_success() {
            return Err(LlmError::ApiStatus {
                status: status.as_u16(),
                body,
            });
        }
        let val: Value = serde_json::from_str(&body)?;
        let mut ids: Vec<String> = val
            .get("data")
            .and_then(Value::as_array)
            .map(|arr| {
                arr.iter()
                    .filter_map(|item| item.get("id").and_then(Value::as_str).map(ToString::to_string))
                    .collect()
            })
            .unwrap_or_default();
        ids.sort();
        Ok(ids)
    }

    pub async fn stream_chat<F>(
        &self,
        profile: &ProviderProfile,
        messages: &[ChatMessage],
        tools: Option<&[Value]>,
        cancel: CancellationToken,
        mut on_chunk: F,
    ) -> LlmResult<StreamResponse>
    where
        F: FnMut(StreamChunk),
    {
        let url = endpoint_url(&profile.base_url, "/chat/completions");
        let serialized_messages: Vec<Value> = messages.iter().map(ChatMessage::to_api_value).collect();
        let mut payload = json!({
            "model": profile.model,
            "messages": serialized_messages,
            "stream": true,
            "temperature": profile.temperature,
            "max_tokens": profile.max_output_tokens,
            "stream_options": { "include_usage": true },
        });
        if let Some(tool_list) = tools {
            if !tool_list.is_empty() {
                payload["tools"] = Value::Array(tool_list.to_vec());
            }
        }

        let mut req = self.http.post(&url).json(&payload);
        if !profile.api_key.trim().is_empty() {
            req = req.bearer_auth(profile.api_key.trim());
        }

        let resp = tokio::select! {
            _ = cancel.cancelled() => return Err(LlmError::Cancelled),
            r = req.send() => r?,
        };

        let status = resp.status();
        if !status.is_success() {
            let body = resp.text().await.unwrap_or_default();
            return Err(LlmError::ApiStatus {
                status: status.as_u16(),
                body,
            });
        }

        let mut byte_stream = resp.bytes_stream();
        let mut buffer = String::new();
        let mut result = StreamResponse::default();
        let mut tool_acc: BTreeMap<usize, ToolCallPayload> = BTreeMap::new();

        const STREAM_IDLE_TIMEOUT_SECS: u64 = 180;
        loop {
            let next = tokio::select! {
                _ = cancel.cancelled() => return Err(LlmError::Cancelled),
                item = tokio::time::timeout(
                    Duration::from_secs(STREAM_IDLE_TIMEOUT_SECS),
                    byte_stream.next(),
                ) => match item {
                    Ok(v) => v,
                    Err(_) => return Err(LlmError::Timeout(STREAM_IDLE_TIMEOUT_SECS)),
                },
            };

            let Some(chunk_res) = next else {
                break;
            };
            let bytes = chunk_res?;
            buffer.push_str(&String::from_utf8_lossy(&bytes));

            while let Some(newline_pos) = buffer.find('\n') {
                let raw_line = buffer[..newline_pos].trim_end_matches('\r').to_string();
                buffer.drain(..=newline_pos);

                if let Some(chunks) = parse_sse_line(&raw_line) {
                    let mut done = false;
                    for ch in chunks {
                        apply_stream_chunk(&mut result, &mut tool_acc, &ch);
                        if matches!(ch, StreamChunk::Done) {
                            done = true;
                        }
                        on_chunk(ch);
                    }
                    if done {
                        result.tool_calls = tool_acc.into_values().collect();
                        return Ok(result);
                    }
                }
            }
        }

        // Flush any trailing line without newline.
        if !buffer.trim().is_empty() {
            if let Some(chunks) = parse_sse_line(buffer.trim_end_matches('\r')) {
                for ch in chunks {
                    apply_stream_chunk(&mut result, &mut tool_acc, &ch);
                    on_chunk(ch);
                }
            }
        }

        result.tool_calls = tool_acc.into_values().collect();
        Ok(result)
    }

    /// Calls OpenAI-compatible `POST /embeddings` for one or more text inputs.
    pub async fn embed_texts(
        &self,
        profile: &ProviderProfile,
        model: &str,
        inputs: &[String],
    ) -> LlmResult<Vec<Vec<f32>>> {
        if inputs.is_empty() {
            return Ok(Vec::new());
        }
        let url = endpoint_url(&profile.base_url, "/embeddings");
        let payload = json!({
            "model": model,
            "input": inputs,
        });
        let mut req = self
            .http
            .post(&url)
            .timeout(Duration::from_secs(30))
            .json(&payload);
        if !profile.api_key.trim().is_empty() {
            req = req.bearer_auth(profile.api_key.trim());
        }
        let resp = req.send().await?;
        let status = resp.status();
        let body = resp.text().await?;
        if !status.is_success() {
            return Err(LlmError::ApiStatus {
                status: status.as_u16(),
                body,
            });
        }
        let val: Value = serde_json::from_str(&body)?;
        let Some(arr) = val.get("data").and_then(Value::as_array) else {
            return Ok(Vec::new());
        };
        let mut pairs: Vec<(usize, Vec<f32>)> = arr
            .iter()
            .enumerate()
            .filter_map(|(i, item)| {
                let idx = item.get("index").and_then(Value::as_u64).unwrap_or(i as u64) as usize;
                let emb = item
                    .get("embedding")
                    .and_then(Value::as_array)?
                    .iter()
                    .filter_map(|v| v.as_f64().map(|f| f as f32))
                    .collect::<Vec<f32>>();
                Some((idx, emb))
            })
            .collect();
        pairs.sort_by_key(|(idx, _)| *idx);
        Ok(pairs.into_iter().map(|(_, v)| v).collect())
    }
}

fn endpoint_url(base_url: &str, path: &str) -> String {
    let base = base_url.trim().trim_end_matches('/');
    format!("{base}{path}")
}

fn apply_stream_chunk(
    acc: &mut StreamResponse,
    tool_acc: &mut BTreeMap<usize, ToolCallPayload>,
    chunk: &StreamChunk,
) {
    match chunk {
        StreamChunk::ContentDelta(d) => acc.content.push_str(d),
        StreamChunk::ReasoningDelta(r) => acc.reasoning_content.push_str(r),
        StreamChunk::ToolCallDelta {
            index,
            id,
            name,
            arguments_delta,
        } => {
            let entry = tool_acc.entry(*index).or_insert_with(|| ToolCallPayload {
                id: String::new(),
                call_type: "function".to_string(),
                function: FunctionCallPayload {
                    name: String::new(),
                    arguments: String::new(),
                },
            });
            if let Some(id_val) = id {
                if !id_val.is_empty() {
                    entry.id = id_val.clone();
                }
            }
            if let Some(name_val) = name {
                if !name_val.is_empty() {
                    entry.function.name.push_str(name_val);
                }
            }
            if let Some(args_val) = arguments_delta {
                entry.function.arguments.push_str(args_val);
            }
        }
        StreamChunk::FinishReason(r) => acc.finish_reason = Some(r.clone()),
        StreamChunk::Usage(u) => acc.usage = Some(*u),
        StreamChunk::Done => {}
    }
}

/// Parses a single SSE line (e.g., `data: {...}` or `data: [DONE]`).
/// Returns `None` for blank lines, comments (`:`), or non-`data:` fields.
pub fn parse_sse_line(line: &str) -> Option<Vec<StreamChunk>> {
    let trimmed = line.trim();
    if trimmed.is_empty() || trimmed.starts_with(':') {
        return None;
    }
    let data = trimmed.strip_prefix("data:")?.trim();
    if data == "[DONE]" {
        return Some(vec![StreamChunk::Done]);
    }
    let val: Value = serde_json::from_str(data).ok()?;
    let mut chunks = Vec::new();

    if let Some(usage) = val.get("usage").and_then(Value::as_object) {
        let prompt_tokens = usage.get("prompt_tokens").and_then(Value::as_u64).unwrap_or(0) as u32;
        let completion_tokens = usage
            .get("completion_tokens")
            .and_then(Value::as_u64)
            .unwrap_or(0) as u32;
        let total_tokens = usage
            .get("total_tokens")
            .and_then(Value::as_u64)
            .unwrap_or((prompt_tokens + completion_tokens) as u64) as u32;
        chunks.push(StreamChunk::Usage(TokenUsage {
            prompt_tokens,
            completion_tokens,
            total_tokens,
        }));
    }

    if let Some(choice) = val
        .get("choices")
        .and_then(Value::as_array)
        .and_then(|arr| arr.first())
    {
        if let Some(delta) = choice.get("delta") {
            if let Some(reasoning) = delta
                .get("reasoning_content")
                .or_else(|| delta.get("reasoning"))
                .and_then(Value::as_str)
            {
                if !reasoning.is_empty() {
                    chunks.push(StreamChunk::ReasoningDelta(reasoning.to_string()));
                }
            }
            if let Some(content) = delta.get("content").and_then(Value::as_str) {
                if !content.is_empty() {
                    chunks.push(StreamChunk::ContentDelta(content.to_string()));
                }
            }
            if let Some(tool_calls) = delta.get("tool_calls").and_then(Value::as_array) {
                for tc in tool_calls {
                    let index = tc.get("index").and_then(Value::as_u64).unwrap_or(0) as usize;
                    let id = tc.get("id").and_then(Value::as_str).map(ToString::to_string);
                    let func = tc.get("function");
                    let name = func
                        .and_then(|f| f.get("name"))
                        .and_then(Value::as_str)
                        .map(ToString::to_string);
                    let arguments_delta = func
                        .and_then(|f| f.get("arguments"))
                        .and_then(Value::as_str)
                        .map(ToString::to_string);
                    chunks.push(StreamChunk::ToolCallDelta {
                        index,
                        id,
                        name,
                        arguments_delta,
                    });
                }
            }
        }
        if let Some(reason) = choice.get("finish_reason").and_then(Value::as_str) {
            chunks.push(StreamChunk::FinishReason(reason.to_string()));
        }
    }

    if chunks.is_empty() {
        None
    } else {
        Some(chunks)
    }
}
