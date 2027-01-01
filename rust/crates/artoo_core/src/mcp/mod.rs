//! Minimal Model Context Protocol (MCP) client supporting stdio & HTTP/SSE transports.
//!
//! Performs JSON-RPC 2.0 `initialize` -> `notifications/initialized` -> `tools/list`
//! and executes `tools/call` against configured MCP servers. Discovered tools are
//! namespaced as `mcp__<server>__<tool>` and gated by Artoo's permission policy.

use std::collections::HashMap;
use std::process::Stdio;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
use tokio::process::Command;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct McpServerConfig {
    pub id: String,
    pub name: String,
    /// `"stdio"` or `"http"`.
    pub transport: String,
    pub command: String,
    pub args: Vec<String>,
    pub url: String,
    pub enabled: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct McpToolInfo {
    pub server_id: String,
    pub server_name: String,
    pub tool_name: String,
    pub namespaced_name: String,
    pub description: String,
    pub input_schema: Value,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct McpServerStatus {
    pub server_id: String,
    pub name: String,
    pub connected: bool,
    pub tool_count: usize,
    pub last_error: Option<String>,
}

#[derive(Clone, Default)]
pub struct McpManager {
    tools: Arc<Mutex<Vec<McpToolInfo>>>,
    statuses: Arc<Mutex<HashMap<String, McpServerStatus>>>,
    http: reqwest::Client,
    next_id: Arc<AtomicU64>,
}

impl McpManager {
    pub fn new() -> Self {
        let http = reqwest::Client::builder()
            .connect_timeout(Duration::from_secs(10))
            .timeout(Duration::from_secs(30))
            .build()
            .unwrap_or_default();
        Self {
            tools: Arc::new(Mutex::new(Vec::new())),
            statuses: Arc::new(Mutex::new(HashMap::new())),
            http,
            next_id: Arc::new(AtomicU64::new(1)),
        }
    }

    pub fn cached_tools(&self) -> Vec<McpToolInfo> {
        self.tools.lock().map(|g| g.clone()).unwrap_or_default()
    }

    pub fn cached_statuses(&self) -> Vec<McpServerStatus> {
        self.statuses
            .lock()
            .map(|g| g.values().cloned().collect())
            .unwrap_or_default()
    }

    pub fn remove_server(&self, server_id: &str) {
        if let Ok(mut tools) = self.tools.lock() {
            tools.retain(|t| t.server_id != server_id);
        }
        if let Ok(mut statuses) = self.statuses.lock() {
            statuses.remove(server_id);
        }
    }

    pub fn schemas(&self) -> Vec<Value> {
        self.cached_tools()
            .into_iter()
            .map(|t| {
                json!({
                    "type": "function",
                    "function": {
                        "name": t.namespaced_name,
                        "description": format!("[MCP:{}] {}", t.server_name, t.description),
                        "parameters": t.input_schema,
                    }
                })
            })
            .collect()
    }

    pub fn find_tool(&self, namespaced_name: &str) -> Option<McpToolInfo> {
        self.tools
            .lock()
            .ok()?
            .iter()
            .find(|t| t.namespaced_name == namespaced_name)
            .cloned()
    }

    pub async fn refresh_server(&self, cfg: &McpServerConfig) -> McpServerStatus {
        if !cfg.enabled {
            self.remove_server(&cfg.id);
            let status = McpServerStatus {
                server_id: cfg.id.clone(),
                name: cfg.name.clone(),
                connected: false,
                tool_count: 0,
                last_error: None,
            };
            if let Ok(mut s) = self.statuses.lock() {
                s.insert(cfg.id.clone(), status.clone());
            }
            return status;
        }

        let res = match cfg.transport.as_str() {
            "http" => self.list_tools_http(cfg).await,
            _ => self.list_tools_stdio(cfg).await,
        };

        let status = match res {
            Ok(list) => {
                let count = list.len();
                if let Ok(mut tools) = self.tools.lock() {
                    tools.retain(|t| t.server_id != cfg.id);
                    tools.extend(list);
                }
                McpServerStatus {
                    server_id: cfg.id.clone(),
                    name: cfg.name.clone(),
                    connected: true,
                    tool_count: count,
                    last_error: None,
                }
            }
            Err(err) => {
                if let Ok(mut tools) = self.tools.lock() {
                    tools.retain(|t| t.server_id != cfg.id);
                }
                McpServerStatus {
                    server_id: cfg.id.clone(),
                    name: cfg.name.clone(),
                    connected: false,
                    tool_count: 0,
                    last_error: Some(err),
                }
            }
        };

        if let Ok(mut statuses) = self.statuses.lock() {
            statuses.insert(cfg.id.clone(), status.clone());
        }
        status
    }

    pub async fn call_tool(
        &self,
        cfg: &McpServerConfig,
        tool_name: &str,
        args: &Value,
    ) -> Result<String, String> {
        let req_id = self.next_id.fetch_add(1, Ordering::Relaxed);
        let call_req = json!({
            "jsonrpc": "2.0",
            "id": req_id,
            "method": "tools/call",
            "params": {
                "name": tool_name,
                "arguments": args,
            }
        });
        let resp = match cfg.transport.as_str() {
            "http" => self.rpc_http(&cfg.url, &call_req).await?,
            _ => self.rpc_stdio_session(cfg, Some(call_req)).await?.1.ok_or_else(|| "Empty MCP response".to_string())?,
        };
        if let Some(err) = resp.get("error") {
            return Err(format!("MCP error: {err}"));
        }
        let result = resp.get("result").cloned().unwrap_or(Value::Null);
        Ok(format_mcp_tool_result(&result))
    }

    async fn list_tools_http(&self, cfg: &McpServerConfig) -> Result<Vec<McpToolInfo>, String> {
        let url = cfg.url.trim();
        if url.is_empty() {
            return Err("MCP HTTP URL is empty.".to_string());
        }
        let init_req = self.init_payload();
        let _ = self.rpc_http(url, &init_req).await?;
        let notif = json!({ "jsonrpc": "2.0", "method": "notifications/initialized" });
        let _ = self.http.post(url).json(&notif).send().await;

        let list_req = json!({
            "jsonrpc": "2.0",
            "id": self.next_id.fetch_add(1, Ordering::Relaxed),
            "method": "tools/list",
            "params": {}
        });
        let resp = self.rpc_http(url, &list_req).await?;
        parse_tools_list(cfg, &resp)
    }

    async fn list_tools_stdio(&self, cfg: &McpServerConfig) -> Result<Vec<McpToolInfo>, String> {
        let (list_resp, _) = self.rpc_stdio_session(cfg, None).await?;
        parse_tools_list(cfg, &list_resp)
    }

    async fn rpc_http(&self, url: &str, payload: &Value) -> Result<Value, String> {
        let resp = self
            .http
            .post(url)
            .header("Accept", "application/json, text/event-stream")
            .json(payload)
            .send()
            .await
            .map_err(|e| format!("HTTP error: {e}"))?;
        let status = resp.status();
        let text = resp
            .text()
            .await
            .map_err(|e| format!("HTTP read error: {e}"))?;
        if !status.is_success() {
            return Err(format!("HTTP {status}: {text}"));
        }
        parse_json_or_sse_body(&text)
    }

    async fn rpc_stdio_session(
        &self,
        cfg: &McpServerConfig,
        call_req: Option<Value>,
    ) -> Result<(Value, Option<Value>), String> {
        if cfg.command.trim().is_empty() {
            return Err("MCP stdio command is empty.".to_string());
        }
        let mut child = Command::new(cfg.command.trim())
            .args(&cfg.args)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .kill_on_drop(true)
            .spawn()
            .map_err(|e| format!("Failed to spawn '{}': {e}", cfg.command))?;

        let mut stdin = child
            .stdin
            .take()
            .ok_or_else(|| "Failed to open MCP stdin".to_string())?;
        let stdout = child
            .stdout
            .take()
            .ok_or_else(|| "Failed to open MCP stdout".to_string())?;
        let mut reader = BufReader::new(stdout).lines();

        let init_id = self.next_id.fetch_add(1, Ordering::Relaxed);
        let init_req = json!({
            "jsonrpc": "2.0",
            "id": init_id,
            "method": "initialize",
            "params": {
                "protocolVersion": "2024-11-05",
                "capabilities": {},
                "clientInfo": { "name": "artoo", "version": env!("CARGO_PKG_VERSION") }
            }
        });
        write_json_line(&mut stdin, &init_req).await?;
        let _ = read_matching_response(&mut reader, init_id).await?;

        let notif = json!({ "jsonrpc": "2.0", "method": "notifications/initialized" });
        write_json_line(&mut stdin, &notif).await?;

        if let Some(call) = call_req {
            let call_id = call.get("id").and_then(Value::as_u64).unwrap_or(0);
            write_json_line(&mut stdin, &call).await?;
            let call_resp = read_matching_response(&mut reader, call_id).await?;
            let _ = child.kill().await;
            return Ok((Value::Null, Some(call_resp)));
        }

        let list_id = self.next_id.fetch_add(1, Ordering::Relaxed);
        let list_req = json!({
            "jsonrpc": "2.0",
            "id": list_id,
            "method": "tools/list",
            "params": {}
        });
        write_json_line(&mut stdin, &list_req).await?;
        let list_resp = read_matching_response(&mut reader, list_id).await?;
        let _ = child.kill().await;
        Ok((list_resp, None))
    }

    fn init_payload(&self) -> Value {
        json!({
            "jsonrpc": "2.0",
            "id": self.next_id.fetch_add(1, Ordering::Relaxed),
            "method": "initialize",
            "params": {
                "protocolVersion": "2024-11-05",
                "capabilities": {},
                "clientInfo": { "name": "artoo", "version": env!("CARGO_PKG_VERSION") }
            }
        })
    }
}

async fn write_json_line(stdin: &mut tokio::process::ChildStdin, val: &Value) -> Result<(), String> {
    let mut line = serde_json::to_string(val).map_err(|e| e.to_string())?;
    line.push('\n');
    stdin
        .write_all(line.as_bytes())
        .await
        .map_err(|e| format!("MCP write failed: {e}"))?;
    stdin
        .flush()
        .await
        .map_err(|e| format!("MCP flush failed: {e}"))?;
    Ok(())
}

async fn read_matching_response(
    reader: &mut tokio::io::Lines<BufReader<tokio::process::ChildStdout>>,
    expected_id: u64,
) -> Result<Value, String> {
    let fut = async {
        while let Some(line) = reader.next_line().await.map_err(|e| format!("MCP read: {e}"))? {
            let trimmed = line.trim();
            if trimmed.is_empty() {
                continue;
            }
            if let Ok(val) = serde_json::from_str::<Value>(trimmed) {
                if val.get("id").and_then(Value::as_u64) == Some(expected_id) {
                    return Ok(val);
                }
            }
        }
        Err("MCP server closed stdout before responding.".to_string())
    };
    tokio::time::timeout(Duration::from_secs(15), fut)
        .await
        .map_err(|_| "MCP server timed out.".to_string())?
}

fn parse_json_or_sse_body(text: &str) -> Result<Value, String> {
    let trimmed = text.trim();
    if let Ok(val) = serde_json::from_str::<Value>(trimmed) {
        return Ok(val);
    }
    // Extract last JSON `data:` line from an SSE response.
    let mut last = None;
    for line in trimmed.lines() {
        if let Some(payload) = line.strip_prefix("data:") {
            let clean = payload.trim();
            if let Ok(val) = serde_json::from_str::<Value>(clean) {
                last = Some(val);
            }
        }
    }
    last.ok_or_else(|| format!("Invalid MCP JSON/SSE response: {}", &trimmed[..trimmed.len().min(200)]))
}

fn parse_tools_list(cfg: &McpServerConfig, resp: &Value) -> Result<Vec<McpToolInfo>, String> {
    if let Some(err) = resp.get("error") {
        return Err(format!("MCP tools/list error: {err}"));
    }
    let arr = resp
        .get("result")
        .and_then(|r| r.get("tools"))
        .and_then(Value::as_array)
        .cloned()
        .unwrap_or_default();
    let sname = sanitize_ident(&cfg.name);
    let mut out = Vec::new();
    for item in arr {
        let Some(name) = item.get("name").and_then(Value::as_str) else {
            continue;
        };
        let description = item
            .get("description")
            .and_then(Value::as_str)
            .unwrap_or("")
            .to_string();
        let input_schema = item
            .get("inputSchema")
            .cloned()
            .unwrap_or_else(|| json!({ "type": "object", "properties": {} }));
        out.push(McpToolInfo {
            server_id: cfg.id.clone(),
            server_name: cfg.name.clone(),
            tool_name: name.to_string(),
            namespaced_name: format!("mcp__{sname}__{}", sanitize_ident(name)),
            description,
            input_schema,
        });
    }
    Ok(out)
}

fn sanitize_ident(raw: &str) -> String {
    let cleaned: String = raw
        .chars()
        .map(|c| if c.is_ascii_alphanumeric() { c.to_ascii_lowercase() } else { '_' })
        .collect();
    cleaned.trim_matches('_').to_string()
}

fn format_mcp_tool_result(result: &Value) -> String {
    if let Some(content) = result.get("content").and_then(Value::as_array) {
        let mut parts = Vec::new();
        for item in content {
            if let Some(text) = item.get("text").and_then(Value::as_str) {
                parts.push(text.to_string());
            } else {
                parts.push(item.to_string());
            }
        }
        if !parts.is_empty() {
            return parts.join("\n");
        }
    }
    serde_json::to_string_pretty(result).unwrap_or_else(|_| result.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_sse_and_tools_list() {
        let sse = "event: message\ndata: {\"jsonrpc\":\"2.0\",\"id\":1,\"result\":{\"tools\":[{\"name\":\"get_time\",\"description\":\"Current time\",\"inputSchema\":{\"type\":\"object\"}}]}}\n\n";
        let val = parse_json_or_sse_body(sse).unwrap();
        let cfg = McpServerConfig {
            id: "s1".to_string(),
            name: "Clock Server".to_string(),
            transport: "http".to_string(),
            command: String::new(),
            args: vec![],
            url: "http://127.0.0.1:9999/mcp".to_string(),
            enabled: true,
        };
        let tools = parse_tools_list(&cfg, &val).unwrap();
        assert_eq!(tools.len(), 1);
        assert_eq!(tools[0].namespaced_name, "mcp__clock_server__get_time");
    }
}
