import 'dart:convert';
import 'dart:io';

/// Resolves portable directories relative to the executable (or `$APPIMAGE`
/// parent directory when launched from an AppImage), falling back to `$HOME`.
class PortablePaths {
  PortablePaths._();

  static String _dirname(String filePath) {
    final sep = Platform.pathSeparator;
    final idx = filePath.lastIndexOf(sep);
    return idx > 0 ? filePath.substring(0, idx) : sep;
  }

  static String _join(String a, String b) =>
      a.endsWith(Platform.pathSeparator) ? '$a$b' : '$a${Platform.pathSeparator}$b';

  static String executableDir() {
    final appImage = Platform.environment['APPIMAGE'];
    if (appImage != null && appImage.isNotEmpty) {
      return _dirname(appImage);
    }
    return File(Platform.resolvedExecutable).parent.path;
  }

  /// Candidate voice directories searched in priority order.
  static List<String> voiceDirs() {
    final binDir = executableDir();
    final home = Platform.environment['HOME'] ?? '.';
    return [
      _join(binDir, 'voices'),
      _join(_join(binDir, 'artoo_data'), 'voices'),
      _join(_join(binDir, 'data'), 'voices'),
      _join(home, '.local/share/artoo/voices'),
    ];
  }

  static String? resolvePortableSettingsFile() {
    final binDir = executableDir();
    for (final candidate in [
      _join(_join(binDir, 'artoo_data'), 'settings.json'),
      _join(_join(binDir, 'data'), 'settings.json'),
      _join(binDir, 'settings.json'),
    ]) {
      if (File(candidate).existsSync()) return candidate;
    }
    final portableDir = Directory(_join(binDir, 'artoo_data'));
    if (portableDir.existsSync() || File(_join(binDir, 'portable')).existsSync()) {
      return _join(portableDir.path, 'settings.json');
    }
    return null;
  }

  static Future<Map<String, dynamic>> loadPortableSettings() async {
    final path = resolvePortableSettingsFile();
    if (path == null) return const {};
    try {
      final f = File(path);
      if (!f.existsSync()) return const {};
      final decoded = jsonDecode(await f.readAsString());
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return const {};
  }

  static Future<void> savePortableSetting(String key, dynamic value) async {
    final path = resolvePortableSettingsFile();
    if (path == null) return;
    try {
      final f = File(path);
      await f.parent.create(recursive: true);
      final map = Map<String, dynamic>.from(await loadPortableSettings());
      map[key] = value;
      await f.writeAsString(const JsonEncoder.withIndent('  ').convert(map));
    } catch (_) {}
  }
}
