import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_app/services/instrument_audio.dart';
import 'package:workout_app/services/instrument_haptics.dart';

const _acousticAuraModeKey = 'app_acoustic_aura_mode';
const _audioColorShiftKey = 'creative_audio_color_shift';
const _audioRimGlowKey = 'creative_audio_rim_glow';
const _audioHapticsKey = 'creative_audio_haptics';
const _scrollGlassHapticsKey = 'creative_scroll_glass_haptics';

final appAcousticAuraModeProvider =
    StateNotifierProvider<AppAcousticAuraModeController, AppAcousticAuraMode>((
      ref,
    ) {
      return AppAcousticAuraModeController();
    });

class AppAcousticAuraModeController
    extends StateNotifier<AppAcousticAuraMode> {
  bool _loaded = false;
  AppAcousticAuraMode? _pending;

  AppAcousticAuraModeController({AppAcousticAuraMode? initialMode})
    : super(initialMode ?? AppAcousticAuraMode.off) {
    InstrumentAudio.instance.setMode(state);
    if (initialMode != null) {
      _loaded = true;
    } else {
      unawaited(_load());
    }
  }

  static Future<AppAcousticAuraMode> loadInitialMode() async {
    final prefs = await SharedPreferences.getInstance();
    return _parse(prefs.getString(_acousticAuraModeKey));
  }

  static AppAcousticAuraMode _parse(String? value) {
    switch (value) {
      case 'subtle':
        return AppAcousticAuraMode.subtle;
      case 'reactive':
        return AppAcousticAuraMode.reactive;
      case 'off':
      default:
        return AppAcousticAuraMode.off;
    }
  }

  Future<void> _load() async {
    final saved = await loadInitialMode();
    if (_pending == null) {
      state = saved;
      InstrumentAudio.instance.setMode(saved);
    }
    _loaded = true;
    final pending = _pending;
    if (pending != null) {
      _pending = null;
      await setMode(pending);
    }
  }

  Future<void> setMode(AppAcousticAuraMode mode) async {
    InstrumentAudio.instance.setMode(mode);
    if (!_loaded) {
      _pending = mode;
      state = mode;
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_acousticAuraModeKey, mode.name);
    state = mode;
  }
}

/// Persisted acoustic-tuning toggles displayed in `SettingsCreativePlatformScreen`.
@immutable
class CreativePlatformPrefs {
  final bool audioColorShiftEnabled;
  final bool audioRimGlowEnabled;
  final bool audioHapticsEnabled;
  final bool scrollGlassHapticsEnabled;

  const CreativePlatformPrefs({
    this.audioColorShiftEnabled = true,
    this.audioRimGlowEnabled = true,
    this.audioHapticsEnabled = false,
    this.scrollGlassHapticsEnabled = false,
  });

  CreativePlatformPrefs copyWith({
    bool? audioColorShiftEnabled,
    bool? audioRimGlowEnabled,
    bool? audioHapticsEnabled,
    bool? scrollGlassHapticsEnabled,
  }) => CreativePlatformPrefs(
    audioColorShiftEnabled:
        audioColorShiftEnabled ?? this.audioColorShiftEnabled,
    audioRimGlowEnabled: audioRimGlowEnabled ?? this.audioRimGlowEnabled,
    audioHapticsEnabled: audioHapticsEnabled ?? this.audioHapticsEnabled,
    scrollGlassHapticsEnabled:
        scrollGlassHapticsEnabled ?? this.scrollGlassHapticsEnabled,
  );
}

final creativePlatformPrefsProvider =
    StateNotifierProvider<CreativePlatformPrefsController, CreativePlatformPrefs>(
      (ref) => CreativePlatformPrefsController(),
    );

class CreativePlatformPrefsController
    extends StateNotifier<CreativePlatformPrefs> {
  bool _loaded = false;

  CreativePlatformPrefsController({CreativePlatformPrefs? initial})
    : super(initial ?? const CreativePlatformPrefs()) {
    _sync(state);
    if (initial != null) {
      _loaded = true;
    } else {
      unawaited(_load());
    }
  }

  static Future<CreativePlatformPrefs> loadInitial() async {
    final prefs = await SharedPreferences.getInstance();
    return CreativePlatformPrefs(
      audioColorShiftEnabled: prefs.getBool(_audioColorShiftKey) ?? true,
      audioRimGlowEnabled: prefs.getBool(_audioRimGlowKey) ?? true,
      audioHapticsEnabled: prefs.getBool(_audioHapticsKey) ?? false,
      scrollGlassHapticsEnabled: prefs.getBool(_scrollGlassHapticsKey) ?? false,
    );
  }

  void _sync(CreativePlatformPrefs p) {
    InstrumentAudio.instance.syncCreativePrefs(
      colorShiftEnabled: p.audioColorShiftEnabled,
      rimGlowEnabled: p.audioRimGlowEnabled,
      audioHapticsEnabled: p.audioHapticsEnabled,
    );
    InstrumentHaptics.instance.setScrollGlassHapticsEnabled(
      p.scrollGlassHapticsEnabled,
    );
  }

  Future<void> _load() async {
    final loaded = await loadInitial();
    if (!_loaded) {
      state = loaded;
      _sync(loaded);
      _loaded = true;
    }
  }

  Future<void> setAudioColorShift(bool value) async {
    state = state.copyWith(audioColorShiftEnabled: value);
    _sync(state);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_audioColorShiftKey, value);
  }

  Future<void> setAudioRimGlow(bool value) async {
    state = state.copyWith(audioRimGlowEnabled: value);
    _sync(state);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_audioRimGlowKey, value);
  }

  Future<void> setAudioHaptics(bool value) async {
    state = state.copyWith(audioHapticsEnabled: value);
    _sync(state);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_audioHapticsKey, value);
  }

  Future<void> setScrollGlassHaptics(bool value) async {
    state = state.copyWith(scrollGlassHapticsEnabled: value);
    _sync(state);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_scrollGlassHapticsKey, value);
  }
}
