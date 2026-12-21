import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_app/services/instrument_haptics.dart';

const _hapticsModeKey = 'app_haptics_mode';

final appHapticsModeProvider =
    StateNotifierProvider<AppHapticsModeController, AppHapticsMode>((ref) {
      return AppHapticsModeController();
    });

class AppHapticsModeController extends StateNotifier<AppHapticsMode> {
  bool _loaded = false;
  AppHapticsMode? _pending;

  AppHapticsModeController({AppHapticsMode? initialMode})
    : super(initialMode ?? AppHapticsMode.instrument) {
    InstrumentHaptics.instance.setMode(state);
    if (initialMode != null) {
      _loaded = true;
    } else {
      unawaited(_load());
    }
  }

  static Future<AppHapticsMode> loadInitialMode() async {
    final prefs = await SharedPreferences.getInstance();
    return _parse(prefs.getString(_hapticsModeKey));
  }

  static AppHapticsMode _parse(String? value) {
    switch (value) {
      case 'off':
        return AppHapticsMode.off;
      case 'subtle':
        return AppHapticsMode.subtle;
      case 'instrument':
      default:
        return AppHapticsMode.instrument;
    }
  }

  Future<void> _load() async {
    final saved = await loadInitialMode();
    if (_pending == null) {
      state = saved;
      InstrumentHaptics.instance.setMode(saved);
    }
    _loaded = true;
    final pending = _pending;
    if (pending != null) {
      _pending = null;
      await setMode(pending);
    }
  }

  Future<void> setMode(AppHapticsMode mode) async {
    InstrumentHaptics.instance.setMode(mode);
    if (!_loaded) {
      _pending = mode;
      state = mode;
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_hapticsModeKey, mode.name);
    state = mode;
  }
}
