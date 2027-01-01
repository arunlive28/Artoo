import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app_shell.dart';
import 'src/rust/frb_generated.dart';
import 'themes/app_themes.dart';

const _themePrefsKey = 'artoo.theme_id';

Future<void> _initRustBridge() async {
  final exeDir = File(Platform.resolvedExecutable).parent.path;
  final bundledLib = File('$exeDir/lib/libartoo_ffi.so');
  final lib = bundledLib.existsSync()
      ? ExternalLibrary.open(bundledLib.path)
      : ExternalLibrary.open('libartoo_ffi.so');
  await RustLib.init(externalLibrary: lib);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _initRustBridge();

  final prefs = await SharedPreferences.getInstance();
  final savedThemeId = prefs.getString(_themePrefsKey);
  AppThemeController.instance.setById(savedThemeId ?? AppPalettes.liquidGlass.id);
  AppThemeController.instance.addListener(() {
    prefs.setString(_themePrefsKey, AppThemeController.instance.current.id);
  });

  runApp(
    const ProviderScope(
      child: ArtooApp(),
    ),
  );
}

class ArtooApp extends StatelessWidget {
  const ArtooApp({super.key});

  @override
  Widget build(BuildContext context) {
    return AppThemeScope(
      builder: (context, theme) => MaterialApp(
        title: 'Artoo',
        debugShowCheckedModeBanner: false,
        theme: theme,
        home: const AppShell(),
      ),
    );
  }
}
