import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/portable_paths.dart';
import '../../themes/app_themes.dart';
import 'local_stt_service.dart';

enum LocalTtsEngine {
  auto('Auto (Supertonic/Piper)'),
  supertonic3('Supertonic 3'),
  piperEn('Piper (English)'),
  piperHi('Piper (Hindi)'),
  spdSay('spd-say'),
  espeakNg('espeak-ng'),
  espeak('espeak'),
  custom('Custom CLI');

  final String label;
  const LocalTtsEngine(this.label);
}

/// Strips markdown formatting and fenced code blocks so local TTS reads
/// clean, natural prose instead of punctuation noise.
String stripMarkdownForSpeech(String raw) {
  var text = raw;
  text = text.replaceAll(RegExp(r'```[\s\S]*?```'), ' code block. ');
  text = text.replaceAllMapped(
    RegExp(r'`([^`]+)`'),
    (m) => m.group(1) ?? '',
  );
  text = text.replaceAll(RegExp(r'!\[[^\]]*\]\([^)]+\)'), '');
  text = text.replaceAllMapped(
    RegExp(r'\[([^\]]+)\]\([^)]+\)'),
    (m) => m.group(1) ?? '',
  );
  text = text.replaceAll(RegExp(r'https?://\S+'), '');
  text = text.replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '');
  text = text.replaceAll(RegExp(r'^\s*[-*+]\s+', multiLine: true), '');
  text = text.replaceAll(RegExp(r'^\s*>\s*', multiLine: true), '');
  text = text.replaceAll(RegExp(r'[*_~]+'), '');
  text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return text;
}

bool _containsDevanagari(String text) =>
    RegExp(r'[\u0900-\u097F]').hasMatch(text);

/// Builds the CLI arguments for `sherpa-onnx-offline-tts` using Supertonic 3.
List<String> buildSupertonicArgs({
  required String modelDir,
  required int sid,
  required double speed,
  required String outputWav,
  required String text,
}) {
  return [
    '--supertonic-duration-predictor=$modelDir/duration_predictor.int8.onnx',
    '--supertonic-text-encoder=$modelDir/text_encoder.int8.onnx',
    '--supertonic-vector-estimator=$modelDir/vector_estimator.int8.onnx',
    '--supertonic-vocoder=$modelDir/vocoder.int8.onnx',
    '--supertonic-tts-json=$modelDir/tts.json',
    '--supertonic-unicode-indexer=$modelDir/unicode_indexer.bin',
    '--supertonic-voice-style=$modelDir/voice.bin',
    '--sid=$sid',
    '--speed=${speed.toStringAsFixed(2)}',
    '--output-filename=$outputWav',
    text,
  ];
}

/// Applies a subtle sci-fi droid modulation chain (light ring-mod shimmer +
/// gentle soft-clipping) directly to signed 16-bit little-endian mono PCM.
Uint8List applyDroidFxToPcm16(
  Uint8List pcmBytes, {
  required int sampleRate,
  double carrierHz = 46.0,
  double mix = 0.28,
}) {
  final sampleCount = pcmBytes.lengthInBytes ~/ 2;
  if (sampleCount == 0) return pcmBytes;
  final out = Uint8List(sampleCount * 2);
  final inData = ByteData.sublistView(pcmBytes);
  final outData = ByteData.sublistView(out);
  final twoPiFreq = 2.0 * math.pi * carrierHz / sampleRate;
  var prev = 0.0;

  for (var i = 0; i < sampleCount; i++) {
    final s = inData.getInt16(i * 2, Endian.little) / 32768.0;
    // Slight bandpass tilt + subtle ring modulation keeps speech crisp & intelligible.
    final hp = s - 0.14 * prev;
    prev = s;
    final mod = math.sin(twoPiFreq * i);
    var y = hp * (1.0 - mix) + (hp * mod) * mix;
    // Gentle soft saturation for small droid speaker presence.
    y = (y * 1.18).clamp(-1.0, 1.0);
    final int16 = (y * 32767.0).round().clamp(-32768, 32767);
    outData.setInt16(i * 2, int16, Endian.little);
  }
  return out;
}

/// Synthesizes a quick two-tone Artoo droid confirmation chirp (S16_LE mono).
Uint8List generateDroidChirpPcm16({
  int sampleRate = 22050,
  bool ascending = true,
}) {
  final freqs = ascending ? const [880.0, 1320.0] : const [1180.0, 760.0];
  final noteSamples = (sampleRate * 0.055).round();
  final gapSamples = (sampleRate * 0.015).round();
  final total = noteSamples * 2 + gapSamples;
  final out = Uint8List(total * 2);
  final data = ByteData.sublistView(out);

  for (var n = 0; n < 2; n++) {
    final f = freqs[n];
    final offset = n * (noteSamples + gapSamples);
    for (var i = 0; i < noteSamples; i++) {
      final t = i / noteSamples;
      final env = math.sin(math.pi * t) * 0.18;
      final sample = math.sin(2.0 * math.pi * f * (i / sampleRate)) * env;
      final v = (sample * 32767.0).round().clamp(-32768, 32767);
      data.setInt16((offset + i) * 2, v, Endian.little);
    }
  }
  return out;
}

/// Parses a standard uncompressed 16-bit PCM WAV buffer into `(sampleRate, pcmBytes)`.
(int, Uint8List)? parseWavPcm16(Uint8List wavBytes) {
  if (wavBytes.lengthInBytes < 44) return null;
  final data = ByteData.sublistView(wavBytes);
  if (String.fromCharCodes(wavBytes.sublist(0, 4)) != 'RIFF' ||
      String.fromCharCodes(wavBytes.sublist(8, 12)) != 'WAVE') {
    return null;
  }
  var offset = 12;
  var sampleRate = 24000;
  while (offset + 8 <= wavBytes.lengthInBytes) {
    final chunkId = String.fromCharCodes(wavBytes.sublist(offset, offset + 4));
    final chunkSize = data.getUint32(offset + 4, Endian.little);
    final payloadStart = offset + 8;
    if (payloadStart + chunkSize > wavBytes.lengthInBytes) break;
    if (chunkId == 'fmt ' && chunkSize >= 16) {
      sampleRate = data.getUint32(payloadStart + 4, Endian.little);
    } else if (chunkId == 'data') {
      return (
        sampleRate,
        Uint8List.fromList(
          wavBytes.sublist(payloadStart, payloadStart + chunkSize),
        ),
      );
    }
    offset = payloadStart + chunkSize + (chunkSize.isOdd ? 1 : 0);
  }
  return null;
}

class LocalTtsService extends ChangeNotifier {
  static const _kAutoSpeak = 'artoo.tts_auto_speak';
  static const _kEngine = 'artoo.tts_engine';
  static const _kRate = 'artoo.tts_rate';
  static const _kCustomCmd = 'artoo.tts_custom_cmd';
  static const _kSupertonicSid = 'artoo.tts_supertonic_sid';
  static const _kDroidFx = 'artoo.tts_droid_fx';
  static const _kPiperEnVoice = 'artoo.tts_piper_en_voice';
  static const _kPiperHiVoice = 'artoo.tts_piper_hi_voice';

  bool autoSpeak = false;
  LocalTtsEngine engine = LocalTtsEngine.auto;

  /// Speech rate from `-100` (slow) to `+100` (fast); `0` is normal.
  int rate = 0;
  String customCommand = '';

  /// Supertonic 3 speaker ID (`0..9`). Defaults to `7` (preferred Hindi voice).
  int supertonicSid = 7;

  /// Applies subtle robotic ring-mod shimmer + short droid confirmation chirps.
  bool droidFx = false;

  String selectedPiperEnVoice = '';
  String selectedPiperHiVoice = '';
  List<String> discoveredPiperEnVoices = const [];
  List<String> discoveredPiperHiVoices = const [];

  List<LocalTtsEngine> availableEngines = const [];
  String? _sherpaBin;
  String? _supertonicModelDir;
  String? _piperBin;
  String? _piperEnModel;
  String? _piperHiModel;
  String? _audioPlayer;
  Process? _proc;
  Process? _playerProc;
  Timer? _pulseTimer;
  bool _isSpeaking = false;
  String? _activeKey;

  bool get isSpeaking => _isSpeaking;
  String? get activeKey => _activeKey;
  bool get hasSupertonic3 => _sherpaBin != null && _supertonicModelDir != null;
  VoidCallback? onSpeechPulse;

  static String artooVoicesDir() {
    for (final dir in PortablePaths.voiceDirs()) {
      if (Directory(dir).existsSync()) return dir;
    }
    return PortablePaths.voiceDirs().last;
  }

  Future<void> loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final portable = await PortablePaths.loadPortableSettings();
    autoSpeak = (portable[_kAutoSpeak] as bool?) ??
        prefs.getBool(_kAutoSpeak) ??
        false;
    final savedEngine = (portable[_kEngine] as String?) ??
        prefs.getString(_kEngine);
    if (savedEngine != null) {
      engine = LocalTtsEngine.values.firstWhere(
        (e) => e.name == savedEngine,
        orElse: () => LocalTtsEngine.auto,
      );
    }
    rate = (portable[_kRate] as int?) ?? prefs.getInt(_kRate) ?? 0;
    customCommand = (portable[_kCustomCmd] as String?) ??
        prefs.getString(_kCustomCmd) ??
        '';
    supertonicSid = ((portable[_kSupertonicSid] as int?) ??
            prefs.getInt(_kSupertonicSid) ??
            7)
        .clamp(0, 9);
    droidFx = (portable[_kDroidFx] as bool?) ?? prefs.getBool(_kDroidFx) ?? false;
    selectedPiperEnVoice = (portable[_kPiperEnVoice] as String?) ??
        prefs.getString(_kPiperEnVoice) ??
        '';
    selectedPiperHiVoice = (portable[_kPiperHiVoice] as String?) ??
        prefs.getString(_kPiperHiVoice) ??
        '';
    await detectEngines();
    notifyListeners();
  }

  Future<void> savePrefs({
    bool? autoSpeak,
    LocalTtsEngine? engine,
    int? rate,
    String? customCommand,
    int? supertonicSid,
    bool? droidFx,
    String? piperEnVoice,
    String? piperHiVoice,
  }) async {
    if (autoSpeak != null) this.autoSpeak = autoSpeak;
    if (engine != null) this.engine = engine;
    if (rate != null) this.rate = rate.clamp(-100, 100);
    if (customCommand != null) this.customCommand = customCommand.trim();
    if (supertonicSid != null) this.supertonicSid = supertonicSid.clamp(0, 9);
    if (droidFx != null) this.droidFx = droidFx;
    if (piperEnVoice != null) selectedPiperEnVoice = piperEnVoice;
    if (piperHiVoice != null) selectedPiperHiVoice = piperHiVoice;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kAutoSpeak, this.autoSpeak);
    await prefs.setString(_kEngine, this.engine.name);
    await prefs.setInt(_kRate, this.rate);
    await prefs.setString(_kCustomCmd, this.customCommand);
    await prefs.setInt(_kSupertonicSid, this.supertonicSid);
    await prefs.setBool(_kDroidFx, this.droidFx);
    await prefs.setString(_kPiperEnVoice, selectedPiperEnVoice);
    await prefs.setString(_kPiperHiVoice, selectedPiperHiVoice);

    await PortablePaths.savePortableSetting(_kAutoSpeak, this.autoSpeak);
    await PortablePaths.savePortableSetting(_kEngine, this.engine.name);
    await PortablePaths.savePortableSetting(_kRate, this.rate);
    await PortablePaths.savePortableSetting(_kCustomCmd, this.customCommand);
    await PortablePaths.savePortableSetting(_kSupertonicSid, this.supertonicSid);
    await PortablePaths.savePortableSetting(_kDroidFx, this.droidFx);
    await PortablePaths.savePortableSetting(_kPiperEnVoice, selectedPiperEnVoice);
    await PortablePaths.savePortableSetting(_kPiperHiVoice, selectedPiperHiVoice);

    await detectEngines();
    notifyListeners();
  }

  Future<String?> _findBinary(String name) async {
    if (!Platform.isLinux) return null;
    try {
      final res = await Process.run('which', [name]);
      if (res.exitCode == 0) {
        final path = (res.stdout as String).trim();
        if (path.isNotEmpty) return path;
      }
    } catch (_) {}
    return null;
  }

  bool _isValidSupertonicDir(String dirPath) {
    return File('$dirPath/duration_predictor.int8.onnx').existsSync() &&
        File('$dirPath/text_encoder.int8.onnx').existsSync() &&
        File('$dirPath/vector_estimator.int8.onnx').existsSync() &&
        File('$dirPath/vocoder.int8.onnx').existsSync() &&
        File('$dirPath/tts.json').existsSync() &&
        File('$dirPath/unicode_indexer.bin').existsSync() &&
        File('$dirPath/voice.bin').existsSync();
  }

  Future<void> detectEngines() async {
    if (!Platform.isLinux) {
      availableEngines = const [];
      return;
    }
    final found = <LocalTtsEngine>[];
    final candidateDirs = PortablePaths.voiceDirs();

    // Audio player for raw PCM output from Supertonic 3 / Piper.
    _audioPlayer = await _findBinary('aplay') ??
        await _findBinary('pw-play') ??
        await _findBinary('paplay');

    // Search sherpa-onnx-offline-tts binary & Supertonic 3 int8 model folder.
    String? foundSherpa;
    for (final dir in candidateDirs) {
      for (final rel in const [
        'sherpa-onnx/bin/sherpa-onnx-offline-tts',
        'sherpa-onnx-offline-tts',
      ]) {
        final candidate = '$dir/$rel';
        if (File(candidate).existsSync()) {
          foundSherpa = candidate;
          break;
        }
      }
      if (foundSherpa != null) break;
    }
    _sherpaBin = foundSherpa ?? await _findBinary('sherpa-onnx-offline-tts');

    _supertonicModelDir = null;
    for (final dir in candidateDirs) {
      final d = Directory(dir);
      if (!d.existsSync()) continue;
      final direct = '$dir/supertonic-3';
      if (_isValidSupertonicDir(direct)) {
        _supertonicModelDir = direct;
        break;
      }
      try {
        for (final ent in d.listSync()) {
          if (ent is Directory &&
              ent.path.toLowerCase().contains('supertonic-3') &&
              _isValidSupertonicDir(ent.path)) {
            _supertonicModelDir = ent.path;
            break;
          }
        }
      } catch (_) {}
      if (_supertonicModelDir != null) break;
    }
    if (_sherpaBin != null &&
        _supertonicModelDir != null &&
        _audioPlayer != null) {
      found.add(LocalTtsEngine.supertonic3);
    }

    // Search embedded Piper binary in portable folder first, then $HOME.
    String? foundPiper;
    for (final dir in candidateDirs) {
      final candidate = '$dir/piper/piper';
      if (File(candidate).existsSync()) {
        foundPiper = candidate;
        break;
      }
    }
    _piperBin = foundPiper ?? await _findBinary('piper');

    // Auto-discover complete Piper .onnx + .onnx.json models in voices/ and voices/models/.
    final enModels = <String>[];
    final hiModels = <String>[];
    for (final dir in candidateDirs) {
      for (final sub in const ['', '/models']) {
        final d = Directory('$dir$sub');
        if (!d.existsSync()) continue;
        try {
          for (final ent in d.listSync()) {
            if (ent is! File || !ent.path.endsWith('.onnx')) continue;
            if (!File('${ent.path}.json').existsSync()) continue;
            final name = ent.uri.pathSegments.last;
            if (name.startsWith('hi_') && !hiModels.contains(ent.path)) {
              hiModels.add(ent.path);
            } else if (name.startsWith('en_') && !enModels.contains(ent.path)) {
              enModels.add(ent.path);
            }
          }
        } catch (_) {}
      }
    }
    enModels.sort();
    hiModels.sort();
    discoveredPiperEnVoices = enModels;
    discoveredPiperHiVoices = hiModels;

    _piperEnModel = enModels.firstWhere(
      (p) =>
          selectedPiperEnVoice.isNotEmpty &&
          p.endsWith(selectedPiperEnVoice),
      orElse: () => enModels.firstWhere(
        (p) => p.endsWith('en_US-lessac-medium.onnx'),
        orElse: () => enModels.isNotEmpty ? enModels.first : '',
      ),
    );
    if (_piperEnModel!.isEmpty) _piperEnModel = null;

    _piperHiModel = hiModels.firstWhere(
      (p) =>
          selectedPiperHiVoice.isNotEmpty &&
          p.endsWith(selectedPiperHiVoice),
      orElse: () => hiModels.firstWhere(
        (p) => p.endsWith('hi_IN-priyamvada-medium.onnx'),
        orElse: () => hiModels.isNotEmpty ? hiModels.first : '',
      ),
    );
    if (_piperHiModel!.isEmpty) _piperHiModel = null;

    if (_piperBin != null && _audioPlayer != null && _piperEnModel != null) {
      found.add(LocalTtsEngine.piperEn);
    }
    if (_piperBin != null && _audioPlayer != null && _piperHiModel != null) {
      found.add(LocalTtsEngine.piperHi);
    }

    for (final candidate in const [
      (LocalTtsEngine.spdSay, 'spd-say'),
      (LocalTtsEngine.espeakNg, 'espeak-ng'),
      (LocalTtsEngine.espeak, 'espeak'),
    ]) {
      if (await _findBinary(candidate.$2) != null) {
        found.add(candidate.$1);
      }
    }
    availableEngines = found;
  }

  LocalTtsEngine? _autoResolve(String text) {
    if (availableEngines.contains(LocalTtsEngine.supertonic3)) {
      return LocalTtsEngine.supertonic3;
    }
    if (_containsDevanagari(text) &&
        availableEngines.contains(LocalTtsEngine.piperHi)) {
      return LocalTtsEngine.piperHi;
    }
    if (availableEngines.contains(LocalTtsEngine.piperEn)) {
      return LocalTtsEngine.piperEn;
    }
    if (availableEngines.contains(LocalTtsEngine.piperHi)) {
      return LocalTtsEngine.piperHi;
    }
    if (availableEngines.isNotEmpty) return availableEngines.first;
    return customCommand.trim().isEmpty ? null : LocalTtsEngine.custom;
  }

  LocalTtsEngine? resolveEngine(String text) {
    if (engine == LocalTtsEngine.custom) {
      return customCommand.trim().isEmpty ? _autoResolve(text) : LocalTtsEngine.custom;
    }
    if (engine == LocalTtsEngine.auto) {
      return _autoResolve(text);
    }
    // Gracefully fall back if a previously saved engine is not installed.
    return availableEngines.contains(engine) ? engine : _autoResolve(text);
  }

  List<String> _playerArgs(String playerPath, int sampleRate) {
    return playerPath.endsWith('aplay')
        ? ['-q', '-r', sampleRate.toString(), '-f', 'S16_LE', '-t', 'raw', '-']
        : playerPath.endsWith('pw-play')
            ? ['--rate', sampleRate.toString(), '--channels', '1', '--format', 's16', '-']
            : ['--raw', '--rate=$sampleRate', '--channels=1', '--format=s16le'];
  }

  int _sampleRateForModel(String modelPath) {
    try {
      final cfgFile = File('$modelPath.json');
      if (cfgFile.existsSync()) {
        final decoded =
            jsonDecode(cfgFile.readAsStringSync()) as Map<String, dynamic>;
        final audio = decoded['audio'] as Map<String, dynamic>?;
        final sr = audio?['sample_rate'];
        if (sr is int && sr >= 8000) return sr;
      }
    } catch (_) {}
    return 22050;
  }

  Future<String?> playChirp({bool ascending = true}) async {
    if (!droidFx || !Platform.isLinux) return null;
    final playerPath = _audioPlayer ??= await _findBinary('aplay') ??
        await _findBinary('pw-play') ??
        await _findBinary('paplay');
    if (playerPath == null) return null;
    try {
      const sr = 22050;
      final proc = await Process.start(playerPath, _playerArgs(playerPath, sr));
      proc.stdin.add(generateDroidChirpPcm16(sampleRate: sr, ascending: ascending));
      await proc.stdin.flush();
      await proc.stdin.close();
      unawaited(proc.exitCode);
    } catch (_) {}
    return null;
  }

  Future<String?> speak(String rawText, {String? messageKey}) async {
    final clean = stripMarkdownForSpeech(rawText);
    if (clean.isEmpty) return 'Nothing speakable in this message.';
    if (!Platform.isLinux) {
      return 'Local CLI TTS is currently available on Linux desktop only.';
    }

    await stop();
    if (availableEngines.isEmpty) {
      await detectEngines();
    }
    final resolved = resolveEngine(clean);
    if (resolved == null) {
      return 'No TTS engine found. Install espeak-ng/speech-dispatcher, or see scripts/setup_voice_models.sh at https://github.com/arunlive28/Artoo.';
    }

    try {
      if (resolved == LocalTtsEngine.supertonic3) {
        return await _speakSupertonic3(clean, messageKey: messageKey);
      }
      if (resolved == LocalTtsEngine.piperEn ||
          resolved == LocalTtsEngine.piperHi) {
        final modelPath = resolved == LocalTtsEngine.piperHi
            ? _piperHiModel!
            : _piperEnModel!;
        final piperPath = _piperBin!;
        final piperDir = File(piperPath).parent.path;
        final sampleRate = _sampleRateForModel(modelPath);
        final lengthScale = (1.0 - (rate / 160.0)).clamp(0.55, 1.75);
        final playerPath = _audioPlayer!;

        final piperProc = await Process.start(
          piperPath,
          [
            '--model',
            modelPath,
            '--length_scale',
            lengthScale.toStringAsFixed(2),
            '--output_raw',
          ],
          environment: {
            ...Platform.environment,
            'LD_LIBRARY_PATH': piperDir,
          },
        );
        final playerProc =
            await Process.start(playerPath, _playerArgs(playerPath, sampleRate));

        _proc = piperProc;
        _playerProc = playerProc;
        _isSpeaking = true;
        _activeKey = messageKey;
        notifyListeners();
        _startPulseTimer();

        if (droidFx) {
          playerProc.stdin.add(generateDroidChirpPcm16(sampleRate: sampleRate));
        }

        piperProc.stdout.listen(
          (chunk) {
            if (_playerProc != playerProc) return;
            final bytes = chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
            final out = droidFx
                ? applyDroidFxToPcm16(bytes, sampleRate: sampleRate)
                : bytes;
            playerProc.stdin.add(out);
          },
          onDone: () async {
            try {
              await playerProc.stdin.flush();
              await playerProc.stdin.close();
            } catch (_) {}
          },
          onError: (_) {},
        );

        piperProc.stdin.add(utf8.encode('$clean\n'));
        await piperProc.stdin.flush();
        await piperProc.stdin.close();

        unawaited(
          playerProc.exitCode.whenComplete(() {
            if (_playerProc == playerProc) {
              _clearSpeaking();
            }
          }),
        );
        return null;
      }

      final Process proc;
      switch (resolved) {
        case LocalTtsEngine.spdSay:
          proc = await Process.start(
            'spd-say',
            ['-w', '-e', '-N', 'artoo', '-r', rate.toString()],
          );
          break;
        case LocalTtsEngine.espeakNg:
          final wpm = (170 + (rate * 1.1)).round().clamp(80, 320);
          proc = await Process.start(
            'espeak-ng',
            ['-s', wpm.toString(), '--stdin'],
          );
          break;
        case LocalTtsEngine.espeak:
          final wpm = (170 + (rate * 1.1)).round().clamp(80, 320);
          proc = await Process.start(
            'espeak',
            ['-s', wpm.toString(), '--stdin'],
          );
          break;
        case LocalTtsEngine.custom:
          proc = await Process.start('sh', ['-c', customCommand]);
          break;
        default:
          return 'No local TTS engine available.';
      }

      _proc = proc;
      _isSpeaking = true;
      _activeKey = messageKey;
      notifyListeners();
      _startPulseTimer();

      proc.stdin.add(utf8.encode('$clean\n'));
      await proc.stdin.flush();
      await proc.stdin.close();

      unawaited(
        proc.exitCode.whenComplete(() {
          if (_proc == proc) _clearSpeaking();
        }),
      );
      return null;
    } catch (err) {
      await stop();
      return 'TTS failed: $err';
    }
  }

  Future<String?> _speakSupertonic3(
    String clean, {
    String? messageKey,
  }) async {
    final bin = _sherpaBin!;
    final modelDir = _supertonicModelDir!;
    final playerPath = _audioPlayer!;
    final binDir = File(bin).parent.path;
    final libDir = '$binDir/../lib';
    final speed = (1.0 + (rate / 160.0)).clamp(0.55, 1.85);
    final tmpWav =
        '${Directory.systemTemp.path}/artoo_st3_${DateTime.now().microsecondsSinceEpoch}.wav';

    _isSpeaking = true;
    _activeKey = messageKey;
    notifyListeners();
    _startPulseTimer();

    final args = buildSupertonicArgs(
      modelDir: modelDir,
      sid: supertonicSid,
      speed: speed,
      outputWav: tmpWav,
      text: clean,
    );
    final env = {
      ...Platform.environment,
      'LD_LIBRARY_PATH':
          '$binDir:$libDir:${Platform.environment['LD_LIBRARY_PATH'] ?? ''}',
    };
    final ttsProc = await Process.start(bin, args, environment: env);
    _proc = ttsProc;
    final exitCode = await ttsProc.exitCode;
    if (_proc != ttsProc) {
      // Cancelled while synthesizing.
      try {
        File(tmpWav).deleteSync();
      } catch (_) {}
      return null;
    }
    _proc = null;

    final wavFile = File(tmpWav);
    if (exitCode != 0 || !wavFile.existsSync()) {
      _clearSpeaking();
      return 'Supertonic 3 synthesis failed (exit $exitCode).';
    }

    try {
      final wavBytes = await wavFile.readAsBytes();
      final parsed = parseWavPcm16(wavBytes);
      if (parsed == null) {
        _clearSpeaking();
        return 'Supertonic 3 produced an unreadable WAV file.';
      }
      final sampleRate = parsed.$1;
      var pcm = parsed.$2;
      if (droidFx) {
        pcm = applyDroidFxToPcm16(pcm, sampleRate: sampleRate);
      }
      final playerProc =
          await Process.start(playerPath, _playerArgs(playerPath, sampleRate));
      _playerProc = playerProc;
      if (droidFx) {
        playerProc.stdin.add(generateDroidChirpPcm16(sampleRate: sampleRate));
      }
      playerProc.stdin.add(pcm);
      await playerProc.stdin.flush();
      await playerProc.stdin.close();

      unawaited(
        playerProc.exitCode.whenComplete(() {
          if (_playerProc == playerProc) _clearSpeaking();
          try {
            wavFile.deleteSync();
          } catch (_) {}
        }),
      );
      return null;
    } catch (err) {
      try {
        wavFile.deleteSync();
      } catch (_) {}
      _clearSpeaking();
      return 'Supertonic 3 playback failed: $err';
    }
  }

  void _clearSpeaking() {
    _proc = null;
    _playerProc = null;
    _pulseTimer?.cancel();
    _pulseTimer = null;
    _isSpeaking = false;
    _activeKey = null;
    notifyListeners();
  }

  void _startPulseTimer() {
    _pulseTimer?.cancel();
    _pulseTimer = Timer.periodic(const Duration(milliseconds: 140), (_) {
      onSpeechPulse?.call();
    });
  }

  Future<void> stop() async {
    _pulseTimer?.cancel();
    _pulseTimer = null;
    final proc = _proc;
    final player = _playerProc;
    _proc = null;
    _playerProc = null;
    final wasSpeaking = _isSpeaking;
    _isSpeaking = false;
    _activeKey = null;
    if (player != null) {
      player.kill(ProcessSignal.sigterm);
    }
    if (proc != null) {
      proc.kill(ProcessSignal.sigterm);
      if (Platform.isLinux && engine == LocalTtsEngine.spdSay) {
        try {
          await Process.run('spd-say', ['-S', '-N', 'artoo']);
        } catch (_) {}
      }
    }
    if (wasSpeaking) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    unawaited(stop());
    super.dispose();
  }
}

class LocalTtsDialog extends StatefulWidget {
  final LocalTtsService tts;
  final LocalSttService? stt;

  const LocalTtsDialog({super.key, required this.tts, this.stt});

  @override
  State<LocalTtsDialog> createState() => _LocalTtsDialogState();
}

class _LocalTtsDialogState extends State<LocalTtsDialog> {
  late bool _autoSpeak;
  late LocalTtsEngine _engine;
  late double _rate;
  late int _supertonicSid;
  late bool _droidFx;
  late SttLanguage _sttLang;
  late String _piperEn;
  late String _piperHi;
  late TextEditingController _customCtrl;
  String? _status;

  @override
  void initState() {
    super.initState();
    _autoSpeak = widget.tts.autoSpeak;
    _engine = widget.tts.engine;
    _rate = widget.tts.rate.toDouble();
    _supertonicSid = widget.tts.supertonicSid;
    _droidFx = widget.tts.droidFx;
    _sttLang = widget.stt?.language ?? SttLanguage.auto;
    _piperEn = widget.tts.selectedPiperEnVoice;
    _piperHi = widget.tts.selectedPiperHiVoice;
    _customCtrl = TextEditingController(text: widget.tts.customCommand);
  }

  @override
  void dispose() {
    _customCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await widget.tts.savePrefs(
      autoSpeak: _autoSpeak,
      engine: _engine,
      rate: _rate.round(),
      customCommand: _customCtrl.text,
      supertonicSid: _supertonicSid,
      droidFx: _droidFx,
      piperEnVoice: _piperEn,
      piperHiVoice: _piperHi,
    );
    if (widget.stt != null) {
      await widget.stt!.savePrefs(language: _sttLang);
    }
  }

  Future<void> _testVoice({bool hindi = false}) async {
    await _save();
    final sample = hindi
        ? 'नमस्ते! आरटू हिंदी आवाज़ अब तैयार है।'
        : 'Hello! Artoo voice engine is ready.';
    final err = await widget.tts.speak(sample, messageKey: '__tts_test__');
    if (!mounted) return;
    setState(() => _status = err ?? 'Speaking test line…');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final detected = widget.tts.availableEngines.map((e) => e.label).join(', ');
    final sttStatus = widget.stt == null
        ? null
        : widget.stt!.isReady
            ? 'TinyASR ready (${widget.stt!.detectedModelLabels.join(", ")})'
            : 'TinyASR not installed yet (optional — see scripts/setup_voice_models.sh on GitHub)';

    return Dialog(
      backgroundColor: Colors.transparent,
      child: StyledSurface(
        width: 540,
        padding: const EdgeInsets.all(20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'Voice: TTS & TinyASR Mic',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: p.onSurface,
                    ),
                  ),
                  const Spacer(),
                  Tooltip(
                    message: 'Close',
                    child: IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                ],
              ),
              Text(
                detected.isEmpty
                    ? 'No TTS engine detected yet.'
                    : 'TTS Available: $detected',
                style: TextStyle(
                  fontSize: 11.5,
                  color: p.onSurface.withValues(alpha: 0.72),
                ),
              ),
              if (sttStatus != null) ...[
                const SizedBox(height: 2),
                Text(
                  sttStatus,
                  style: TextStyle(
                    fontSize: 11,
                    color: p.onSurface.withValues(alpha: 0.6),
                  ),
                ),
              ],
              const SizedBox(height: 6),
              Text(
                'Models are searched in <app folder>/voices first, then ~/.local/share/artoo/voices.',
                style: TextStyle(
                  fontSize: 10.5,
                  color: p.onSurface.withValues(alpha: 0.55),
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    onPressed: () async {
                      final dir = LocalTtsService.artooVoicesDir();
                      await Directory(dir).create(recursive: true);
                      if (Platform.isLinux) {
                        await Process.start(
                          'xdg-open',
                          [dir],
                          mode: ProcessStartMode.detached,
                        );
                      }
                    },
                    icon: const Icon(Icons.folder_open_outlined, size: 15),
                    label: const Text(
                      'Open Voices Folder',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      const url =
                          'https://github.com/arunlive28/Artoo/blob/main/scripts/setup_voice_models.sh';
                      await Clipboard.setData(const ClipboardData(text: url));
                      if (Platform.isLinux) {
                        unawaited(
                          Process.start(
                            'xdg-open',
                            [url],
                            mode: ProcessStartMode.detached,
                          ),
                        );
                      }
                      if (!mounted) return;
                      setState(
                        () => _status = 'Opened setup script (URL copied).',
                      );
                    },
                    icon: const Icon(Icons.open_in_new_rounded, size: 15),
                    label: const Text(
                      'Voice Setup Script',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Auto-speak Artoo replies'),
                subtitle: const Text(
                  'Reads each reply aloud offline once streaming finishes.',
                  style: TextStyle(fontSize: 11.5),
                ),
                value: _autoSpeak,
                onChanged: (v) => setState(() => _autoSpeak = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Droid Voice FX'),
                subtitle: const Text(
                  'Adds subtle robotic shimmer + quick Artoo chirps to English & Hindi.',
                  style: TextStyle(fontSize: 11.5),
                ),
                value: _droidFx,
                onChanged: (v) => setState(() => _droidFx = v),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final e in LocalTtsEngine.values)
                    ChoiceChip(
                      label: Text(e.label, style: const TextStyle(fontSize: 11)),
                      selected: _engine == e,
                      onSelected: (_) => setState(() => _engine = e),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              if (_engine == LocalTtsEngine.supertonic3 ||
                  _engine == LocalTtsEngine.auto) ...[
                Row(
                  children: [
                    Text(
                      _supertonicSid == 7
                          ? 'Supertonic 3 Speaker: 7 ★ (Hindi fav)'
                          : 'Supertonic 3 Speaker: $_supertonicSid',
                      style: TextStyle(fontSize: 12, color: p.onSurface),
                    ),
                    Expanded(
                      child: Slider(
                        value: _supertonicSid.toDouble(),
                        min: 0,
                        max: 9,
                        divisions: 9,
                        label: 'Speaker $_supertonicSid',
                        onChanged: (v) =>
                            setState(() => _supertonicSid = v.round()),
                      ),
                    ),
                  ],
                ),
              ],
              if (widget.tts.discoveredPiperEnVoices.length > 1) ...[
                DropdownButtonFormField<String>(
                  initialValue: widget.tts.discoveredPiperEnVoices
                          .any((p) => p.endsWith(_piperEn))
                      ? _piperEn
                      : '',
                  decoration: const InputDecoration(
                    labelText: 'Piper English voice (.onnx)',
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('Default')),
                    for (final path in widget.tts.discoveredPiperEnVoices)
                      DropdownMenuItem(
                        value: path.split('/').last,
                        child: Text(path.split('/').last),
                      ),
                  ],
                  onChanged: (v) => setState(() => _piperEn = v ?? ''),
                ),
                const SizedBox(height: 8),
              ],
              if (widget.tts.discoveredPiperHiVoices.length > 1) ...[
                DropdownButtonFormField<String>(
                  initialValue: widget.tts.discoveredPiperHiVoices
                          .any((p) => p.endsWith(_piperHi))
                      ? _piperHi
                      : '',
                  decoration: const InputDecoration(
                    labelText: 'Piper Hindi voice (.onnx)',
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('Default')),
                    for (final path in widget.tts.discoveredPiperHiVoices)
                      DropdownMenuItem(
                        value: path.split('/').last,
                        child: Text(path.split('/').last),
                      ),
                  ],
                  onChanged: (v) => setState(() => _piperHi = v ?? ''),
                ),
                const SizedBox(height: 8),
              ],
              Row(
                children: [
                  Text(
                    'Speed: ${_rate.round()}',
                    style: TextStyle(fontSize: 12, color: p.onSurface),
                  ),
                  Expanded(
                    child: Slider(
                      value: _rate,
                      min: -100,
                      max: 100,
                      divisions: 20,
                      onChanged: (v) => setState(() => _rate = v),
                    ),
                  ),
                ],
              ),
              if (widget.stt != null) ...[
                const SizedBox(height: 6),
                Text(
                  'Mic Input Language (TinyASR)',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: p.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final l in SttLanguage.values)
                      ChoiceChip(
                        label: Text(l.label, style: const TextStyle(fontSize: 11)),
                        selected: _sttLang == l,
                        onSelected: (_) => setState(() => _sttLang = l),
                      ),
                  ],
                ),
              ],
              if (_engine == LocalTtsEngine.custom) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _customCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Custom local TTS command (reads text on stdin)',
                    hintText:
                        'piper --model ~/voice.onnx --output_raw | aplay -q -r 22050 -f S16_LE -t raw -',
                  ),
                ),
              ],
              if (_status != null) ...[
                const SizedBox(height: 8),
                Text(
                  _status!,
                  style: TextStyle(fontSize: 11.5, color: p.accentB),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _testVoice(hindi: false),
                    icon: const Icon(Icons.volume_up_outlined, size: 16),
                    label: const Text('Test EN'),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    onPressed: () => _testVoice(hindi: true),
                    icon: const Icon(Icons.record_voice_over_outlined, size: 16),
                    label: const Text('Test HI'),
                  ),
                  const SizedBox(width: 6),
                  if (widget.tts.isSpeaking)
                    OutlinedButton.icon(
                      onPressed: () => widget.tts.stop(),
                      icon: const Icon(Icons.stop_rounded, size: 16),
                      label: const Text('Stop'),
                    ),
                  const SizedBox(width: 6),
                  StyledButton(
                    label: 'Save',
                    icon: Icons.check,
                    compact: true,
                    onPressed: () async {
                      await _save();
                      if (context.mounted) Navigator.of(context).pop();
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
