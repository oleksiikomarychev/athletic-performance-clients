import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_app/services/instrument_parallax.dart';

const _parallaxModeKey = 'app_parallax_mode';

final appParallaxModeProvider =
    StateNotifierProvider<AppParallaxModeController, AppParallaxMode>((ref) {
      return AppParallaxModeController();
    });

class AppParallaxModeController extends StateNotifier<AppParallaxMode> {
  bool _loaded = false;
  AppParallaxMode? _pending;

  AppParallaxModeController({AppParallaxMode? initialMode})
    : super(initialMode ?? AppParallaxMode.instrument) {
    InstrumentParallax.instance.setMode(state);
    if (initialMode != null) {
      _loaded = true;
    } else {
      unawaited(_load());
    }
  }

  static Future<AppParallaxMode> loadInitialMode() async {
    final prefs = await SharedPreferences.getInstance();
    return _parse(prefs.getString(_parallaxModeKey));
  }

  static AppParallaxMode _parse(String? value) {
    switch (value) {
      case 'off':
        return AppParallaxMode.off;
      case 'subtle':
        return AppParallaxMode.subtle;
      case 'instrument':
      default:
        return AppParallaxMode.instrument;
    }
  }

  Future<void> _load() async {
    final saved = await loadInitialMode();
    if (_pending == null) {
      state = saved;
      InstrumentParallax.instance.setMode(saved);
    }
    _loaded = true;
    final pending = _pending;
    if (pending != null) {
      _pending = null;
      await setMode(pending);
    }
  }

  Future<void> setMode(AppParallaxMode mode) async {
    InstrumentParallax.instance.setMode(mode);
    if (!_loaded) {
      _pending = mode;
      state = mode;
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_parallaxModeKey, mode.name);
    state = mode;
  }
}
