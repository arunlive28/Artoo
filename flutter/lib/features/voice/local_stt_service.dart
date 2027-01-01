import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/portable_paths.dart';

enum SttLanguage {
  auto('Auto'),
  en('English'),
  hi('Hindi');

  final String label;
  const SttLanguage(this.label);
}

/// Offline microphone speech-to-text powered by TinyASR (`dkaraush/tinyasr`)
/// using Linux's built-in `pw-record` / `parecord` / `arecord` at 16 kHz mono.
class LocalSttService extends ChangeNotifier {
  static const _kSttLang = 'artoo.stt_lang';

  SttLanguage language = SttLanguage.auto;

  String? _recorderBin;
  String? _tinyAsrBin;
  String? _enModelPath;
  String? _hiModelPath;
  String? _recordingWavPath;
  Process? _recProc;

  bool _isRecording = false;
  bool _isTranscribing = false;

  bool get isRecording => _isRecording;
  bool get isTranscribing => _isTranscribing;
  bool get isReady =>
      _recorderBin != null &&
      _tinyAsrBin != null &&
      (_enModelPath != null || _hiModelPath != null);

  List<String> get detectedModelLabels => [
        if (_enModelPath != null) 'EN',
        if (_hiModelPath != null) 'HI',
      ];

  Future<void> loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final portable = await PortablePaths.loadPortableSettings();
    final saved =
        (portable[_kSttLang] as String?) ?? prefs.getString(_kSttLang);
    if (saved != null) {
      language = SttLanguage.values.firstWhere(
        (l) => l.name == saved,
        orElse: () => SttLanguage.auto,
      );
    }
    await detect();
    notifyListeners();
  }

  Future<void> savePrefs({SttLanguage? language}) async {
    if (language != null) this.language = language;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kSttLang, this.language.name);
    await PortablePaths.savePortableSetting(_kSttLang, this.language.name);
    await detect();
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

  Future<void> detect() async {
    if (!Platform.isLinux) return;
    _recorderBin = await _findBinary('pw-record') ??
        await _findBinary('parecord') ??
        await _findBinary('arecord');

    final dirs = PortablePaths.voiceDirs();
    String? foundBin;
    for (final dir in dirs) {
      for (final rel in const [
        'tinyasr/tinyasr',
        'tinyasr/target/release/tinyasr',
      ]) {
        final c = '$dir/$rel';
        if (File(c).existsSync()) {
          foundBin = c;
          break;
        }
      }
      if (foundBin != null) break;
    }
    _tinyAsrBin = foundBin ?? await _findBinary('tinyasr');

    _enModelPath = null;
    _hiModelPath = null;
    for (final dir in dirs) {
      for (final sub in const ['tinyasr/models', 'tinyasr', '']) {
        final base = sub.isEmpty ? dir : '$dir/$sub';
        final d = Directory(base);
        if (!d.existsSync()) continue;
        try {
          for (final ent in d.listSync()) {
            if (ent is! File) continue;
            final name = ent.uri.pathSegments.last.toLowerCase();
            if (!name.endsWith('.tzf') && !name.endsWith('.tzf.gz')) continue;
            if (_hiModelPath == null &&
                (name.contains('hi') || name.contains('hindi'))) {
              _hiModelPath = ent.path;
            }
            if (_enModelPath == null &&
                (name.startsWith('en') || name.contains('-en') || name.contains('_en'))) {
              _enModelPath = ent.path;
            }
          }
        } catch (_) {}
      }
    }
  }

  String? _pickModelPath() {
    switch (language) {
      case SttLanguage.hi:
        return _hiModelPath ?? _enModelPath;
      case SttLanguage.en:
        return _enModelPath ?? _hiModelPath;
      case SttLanguage.auto:
        return _enModelPath ?? _hiModelPath;
    }
  }

  Future<String?> startRecording() async {
    if (!Platform.isLinux) {
      return 'TinyASR mic input is currently available on Linux desktop.';
    }
    if (_isRecording || _isTranscribing) return null;
    await detect();
    if (_recorderBin == null) {
      return 'No microphone recorder found (install pipewire-utils or alsa-utils).';
    }
    if (_tinyAsrBin == null || _pickModelPath() == null) {
      return 'TinyASR is not installed yet. See scripts/setup_voice_models.sh at https://github.com/arunlive28/Artoo to enable offline Hindi & English mic input.';
    }

    final wavPath =
        '${Directory.systemTemp.path}/artoo_mic_${DateTime.now().microsecondsSinceEpoch}.wav';
    _recordingWavPath = wavPath;

    final bin = _recorderBin!;
    final args = bin.endsWith('arecord')
        ? ['-q', '-f', 'S16_LE', '-r', '16000', '-c', '1', wavPath]
        : bin.endsWith('pw-record')
            ? ['--rate', '16000', '--channels', '1', '--format', 's16', wavPath]
            : ['--file-format=wav', '--rate=16000', '--channels=1', '--format=s16le', wavPath];

    try {
      _recProc = await Process.start(bin, args);
      _isRecording = true;
      notifyListeners();
      return null;
    } catch (err) {
      _recordingWavPath = null;
      return 'Could not start mic recording: $err';
    }
  }

  /// Stops recording and returns `(transcribedText, errorMessage)`.
  Future<(String?, String?)> stopAndTranscribe() async {
    final rec = _recProc;
    final wavPath = _recordingWavPath;
    _recProc = null;
    _recordingWavPath = null;
    _isRecording = false;

    if (rec == null || wavPath == null) {
      notifyListeners();
      return (null, null);
    }

    rec.kill(ProcessSignal.sigint);
    try {
      await rec.exitCode.timeout(const Duration(seconds: 2));
    } catch (_) {
      rec.kill(ProcessSignal.sigterm);
    }

    final wavFile = File(wavPath);
    if (!wavFile.existsSync() || wavFile.lengthSync() < 1000) {
      try {
        wavFile.deleteSync();
      } catch (_) {}
      notifyListeners();
      return (null, 'Recording too short.');
    }

    final modelPath = _pickModelPath();
    final bin = _tinyAsrBin;
    if (bin == null || modelPath == null) {
      try {
        wavFile.deleteSync();
      } catch (_) {}
      notifyListeners();
      return (null, 'TinyASR binary or model missing.');
    }

    _isTranscribing = true;
    notifyListeners();

    try {
      final res = await Process.run(bin, [
        '--model',
        modelPath,
        wavPath,
      ]);
      final text = (res.stdout as String).trim();
      if (res.exitCode != 0) {
        final errText = (res.stderr as String).trim();
        return (
          null,
          errText.isEmpty ? 'TinyASR failed (exit ${res.exitCode}).' : errText,
        );
      }
      return (text.isEmpty ? null : text, text.isEmpty ? 'No speech detected.' : null);
    } catch (err) {
      return (null, 'TinyASR error: $err');
    } finally {
      _isTranscribing = false;
      try {
        wavFile.deleteSync();
      } catch (_) {}
      notifyListeners();
    }
  }

  Future<void> cancel() async {
    final rec = _recProc;
    final wavPath = _recordingWavPath;
    _recProc = null;
    _recordingWavPath = null;
    _isRecording = false;
    _isTranscribing = false;
    rec?.kill(ProcessSignal.sigterm);
    if (wavPath != null) {
      try {
        File(wavPath).deleteSync();
      } catch (_) {}
    }
    notifyListeners();
  }

  @override
  void dispose() {
    unawaited(cancel());
    super.dispose();
  }
}
