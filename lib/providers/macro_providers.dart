import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workout_app/models/macro.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/macro_service.dart';

final macroServiceProvider = Provider<MacroService>((ref) {
  return MacroService(apiClient: ApiClient());
});

class MacrosState {
  final bool loading;
  final List<PlanMacro> items;
  final String? error;
  final bool isOfflineFallback;
  final DateTime? savedAt;

  const MacrosState({
    this.loading = false,
    this.items = const [],
    this.error,
    this.isOfflineFallback = false,
    this.savedAt,
  });

  MacrosState copyWith({
    bool? loading,
    List<PlanMacro>? items,
    String? error,
    bool clearError = false,
    bool? isOfflineFallback,
    DateTime? savedAt,
    bool clearSavedAt = false,
  }) =>
      MacrosState(
        loading: loading ?? this.loading,
        items: items ?? this.items,
        error: clearError ? null : (error ?? this.error),
        isOfflineFallback: isOfflineFallback ?? this.isOfflineFallback,
        savedAt: clearSavedAt ? null : (savedAt ?? this.savedAt),
      );
}

class MacrosNotifier extends StateNotifier<MacrosState> {
  final MacroService service;
  final int calendarPlanId;
  int _loadToken = 0;

  MacrosNotifier({required this.service, required this.calendarPlanId})
      : super(const MacrosState());

  Future<void> load() async {
    final token = ++_loadToken;
    state = state.copyWith(
      loading: true,
      clearError: true,
      isOfflineFallback: false,
      clearSavedAt: true,
    );
    bool receivedAny = false;
    try {
      await for (final snapshot in service.listMacrosSWRWithMeta(calendarPlanId)) {
        if (!mounted || token != _loadToken) return;
        receivedAny = true;
        state = state.copyWith(
          loading: false,
          items: snapshot.data,
          clearError: true,
          isOfflineFallback: snapshot.isOfflineFallback,
          savedAt: snapshot.savedAt,
          clearSavedAt: snapshot.savedAt == null,
        );
      }
      if (!mounted || token != _loadToken) return;
      if (!receivedAny) {
        state = state.copyWith(loading: false);
      }
    } catch (e) {
      if (!mounted || token != _loadToken) return;
      state = state.copyWith(loading: false, error: e.toString());
    }
  }

  Future<PlanMacro> create(PlanMacro macro) async {
    try {
      final created = await service.createMacro(
        calendarPlanId: calendarPlanId,
        name: macro.name,
        isActive: macro.isActive,
        priority: macro.priority,
        rule: macro.rule,
      );

      await load();
      return created;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      rethrow;
    }
  }

  Future<PlanMacro> update(PlanMacro macro) async {
    try {
      final updated = await service.updateMacro(
        calendarPlanId: calendarPlanId,
        macroId: macro.id!,
        name: macro.name,
        isActive: macro.isActive,
        priority: macro.priority,
        rule: macro.rule,
      );

      await load();
      return updated;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      rethrow;
    }
  }

  Future<void> delete(int macroId) async {
    try {
      await service.deleteMacro(calendarPlanId: calendarPlanId, macroId: macroId);
      state = state.copyWith(items: state.items.where((m) => m.id != macroId).toList());
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }
}

final macrosNotifierProvider = StateNotifierProvider.family<MacrosNotifier, MacrosState, int>((ref, calendarPlanId) {
  final svc = ref.watch(macroServiceProvider);
  final notifier = MacrosNotifier(service: svc, calendarPlanId: calendarPlanId);
  notifier.load();
  return notifier;
});

