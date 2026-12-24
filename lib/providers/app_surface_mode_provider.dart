import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppSurfaceMode { glass, veil, ghost, reactiveGhost }

class InstrumentSurfaceStyle {
  static final InstrumentSurfaceStyle instance = InstrumentSurfaceStyle();

  final ValueNotifier<AppSurfaceMode> mode = ValueNotifier<AppSurfaceMode>(
    AppSurfaceMode.glass,
  );

  void setMode(AppSurfaceMode next) {
    if (mode.value != next) mode.value = next;
  }

  AppSurfaceMode get currentMode => mode.value;
}

const _surfaceModeKey = 'app_surface_mode';

final appSurfaceModeProvider =
    StateNotifierProvider<AppSurfaceModeController, AppSurfaceMode>((ref) {
      return AppSurfaceModeController();
    });

class AppSurfaceModeController extends StateNotifier<AppSurfaceMode> {
  bool _loaded = false;
  AppSurfaceMode? _pending;

  AppSurfaceModeController({AppSurfaceMode? initialMode})
    : super(initialMode ?? AppSurfaceMode.glass) {
    InstrumentSurfaceStyle.instance.setMode(state);
    if (initialMode != null) {
      _loaded = true;
    } else {
      unawaited(_load());
    }
  }

  static Future<AppSurfaceMode> loadInitialMode() async {
    final prefs = await SharedPreferences.getInstance();
    return _parse(prefs.getString(_surfaceModeKey));
  }

  static AppSurfaceMode _parse(String? value) {
    switch (value) {
      case 'veil':
        return AppSurfaceMode.veil;
      case 'ghost':
        return AppSurfaceMode.ghost;
      case 'reactiveGhost':
        return AppSurfaceMode.reactiveGhost;
      case 'glass':
      default:
        return AppSurfaceMode.glass;
    }
  }

  Future<void> _load() async {
    final saved = await loadInitialMode();
    if (_pending == null) {
      state = saved;
      InstrumentSurfaceStyle.instance.setMode(saved);
    }
    _loaded = true;
    final pending = _pending;
    if (pending != null) {
      _pending = null;
      await setMode(pending);
    }
  }

  Future<void> setMode(AppSurfaceMode mode) async {
    InstrumentSurfaceStyle.instance.setMode(mode);
    if (!_loaded) {
      _pending = mode;
      state = mode;
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_surfaceModeKey, mode.name);
    state = mode;
  }
}
