import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/models/user_profile.dart';
import 'package:workout_app/models/user_summary.dart';
import 'package:workout_app/models/coach_review.dart';
import 'package:workout_app/services/service_locator.dart' as sl;
import 'package:workout_app/providers/app_locale_provider.dart';
import 'package:workout_app/services/workout_session_service.dart';
import 'package:workout_app/models/workout_session.dart';
import 'package:workout_app/models/user_stats.dart';
import 'package:workout_app/constants/profile_constants.dart';


final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient();
});


final workoutSessionServiceProvider = Provider<WorkoutSessionService>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return WorkoutSessionService(apiClient);
});

final sessionsHistorySWRProvider = StreamProvider.family<List<WorkoutSession>, int>((ref, workoutId) {
  final svc = ref.watch(workoutSessionServiceProvider);
  return svc.listSessionsSWR(workoutId);
});

final allSessionsHistorySWRProvider = StreamProvider<List<WorkoutSession>>((ref) {
  final svc = ref.watch(workoutSessionServiceProvider);
  return svc.listAllSessionsSWR();
});

final completedSessionsProviderFamily =
    StreamProvider.family<List<WorkoutSession>, int?>((ref, workoutId) {
  final svc = ref.watch(workoutSessionServiceProvider);
  final source = workoutId != null
      ? svc.listSessionsSWR(workoutId)
      : svc.listAllSessionsSWR();
  return source.map((items) {
    final completed = items
        .where((s) =>
            s.status.toLowerCase() == 'completed' || s.finishedAt != null)
        .toList();
    completed.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return completed.take(20).toList();
  });
});

final completedSessionsProvider = StreamProvider<List<WorkoutSession>>((ref) async* {
  final familyAsync = ref.watch(completedSessionsProviderFamily(null));
  if (familyAsync.hasValue) {
    yield familyAsync.requireValue;
  } else if (familyAsync.hasError) {
    Error.throwWithStackTrace(
      familyAsync.error!,
      familyAsync.stackTrace ?? StackTrace.current,
    );
  } else {
    final items = await ref.watch(completedSessionsProviderFamily(null).future);
    yield items;
  }
});

final userProfileSWRMetaProvider = StreamProvider<SwrSnapshot<UserProfile>>((ref) {
  final svc = ref.watch(sl.profileServiceProvider);
  return svc.fetchProfileSWRWithMeta().asyncMap((snap) async {
    await ref
        .read(appLocaleProvider.notifier)
        .setFromProfileIfUnset(snap.data.settings.locale);
    return snap;
  });
});

final userProfileProvider = StreamProvider<UserProfile>((ref) async* {
  final metaAsync = ref.watch(userProfileSWRMetaProvider);
  if (metaAsync.hasValue) {
    yield metaAsync.requireValue.data;
  } else if (metaAsync.hasError) {
    Error.throwWithStackTrace(
      metaAsync.error!,
      metaAsync.stackTrace ?? StackTrace.current,
    );
  } else {
    final snapshot = await ref.watch(userProfileSWRMetaProvider.future);
    yield snapshot.data;
  }
});

final allUsersProvider = FutureProvider.family<List<UserSummary>, bool>((ref, coach) async {
  final svc = ref.watch(sl.usersServiceProvider);
  return svc.fetchAll(limit: 500, coach: coach);
});

class UserFilters {
  final bool? coach;
  final String? query;
  final List<String>? specializations;
  final List<String>? languages;
  final int? minRate;
  final int? maxRate;
  final String? sortBy;

  const UserFilters({
    this.coach,
    this.query,
    this.specializations,
    this.languages,
    this.minRate,
    this.maxRate,
    this.sortBy,
  });

  UserFilters copyWith({
    bool? coach,
    String? query,
    List<String>? specializations,
    List<String>? languages,
    int? minRate,
    int? maxRate,
    String? sortBy,
  }) {
    return UserFilters(
      coach: coach ?? this.coach,
      query: query ?? this.query,
      specializations: specializations ?? this.specializations,
      languages: languages ?? this.languages,
      minRate: minRate ?? this.minRate,
      maxRate: maxRate ?? this.maxRate,
      sortBy: sortBy ?? this.sortBy,
    );
  }

  bool get isNotEmpty =>
      coach != null ||
      (query != null && query!.trim().isNotEmpty) ||
      specializations != null ||
      languages != null ||
      minRate != null ||
      maxRate != null ||
      sortBy != null;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UserFilters &&
          runtimeType == other.runtimeType &&
          coach == other.coach &&
          query == other.query &&
          _listEquals(specializations, other.specializations) &&
          _listEquals(languages, other.languages) &&
          minRate == other.minRate &&
          maxRate == other.maxRate &&
          sortBy == other.sortBy;

  @override
  int get hashCode =>
      coach.hashCode ^
      query.hashCode ^
      specializations.hashCode ^
      languages.hashCode ^
      minRate.hashCode ^
      maxRate.hashCode ^
      sortBy.hashCode;

  bool _listEquals(List<dynamic>? a, List<dynamic>? b) {
    if (a == null && b == null) return true;
    if (a == null || b == null) return false;
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

final coachesCatalogProvider =
    FutureProvider.family<CoachCatalogResponse, UserFilters>((ref, filters) async {
      final svc = ref.watch(sl.usersServiceProvider);
      return svc.fetchCoachesCatalog(
        q: filters.query,
        specializations: filters.specializations,
        languages: filters.languages,
        minRate: filters.minRate,
        maxRate: filters.maxRate,
        sortBy: filters.sortBy ?? 'recommended',
        limit: 100,
      );
    });

final filteredUsersProvider = FutureProvider.family<List<UserSummary>, UserFilters>((ref, filters) async {
  final svc = ref.watch(sl.usersServiceProvider);
  if (filters.coach == true) {
    final catalog = await svc.fetchCoachesCatalog(
      q: filters.query,
      specializations: filters.specializations,
      languages: filters.languages,
      minRate: filters.minRate,
      maxRate: filters.maxRate,
      sortBy: filters.sortBy ?? 'recommended',
      limit: 100,
    );
    return catalog.items;
  }
  return svc.fetchAll(
    limit: 500,
    coach: false,
    specializations: filters.specializations,
    languages: filters.languages,
    minRate: filters.minRate,
    maxRate: filters.maxRate,
    sortBy: filters.sortBy,
  );
});

final publicUserProfileSWRMetaProvider =
    StreamProvider.family<SwrSnapshot<UserProfile>, String>((ref, userId) {
  final svc = ref.watch(sl.profileServiceProvider);
  return svc.fetchProfileByIdSWRWithMeta(userId);
});

final publicUserProfileProvider =
    StreamProvider.family<UserProfile, String>((ref, userId) async* {
  final metaAsync = ref.watch(publicUserProfileSWRMetaProvider(userId));
  if (metaAsync.hasValue) {
    yield metaAsync.requireValue.data;
  } else if (metaAsync.hasError) {
    Error.throwWithStackTrace(
      metaAsync.error!,
      metaAsync.stackTrace ?? StackTrace.current,
    );
  } else {
    final snapshot =
        await ref.watch(publicUserProfileSWRMetaProvider(userId).future);
    yield snapshot.data;
  }
});

final publicActivePlanProvider =
    StreamProvider.family<Map<String, dynamic>?, String>((ref, userId) {
  final svc = ref.watch(sl.profileServiceProvider);
  return svc.fetchPublicActivePlanSWR(userId);
});

final publicWorkoutsProvider = FutureProvider.family<List<Map<String, dynamic>>, String>((ref, userId) async {
  final svc = ref.watch(sl.profileServiceProvider);
  return svc.fetchPublicWorkouts(userId, limit: 10);
});

final authorPublicPlansProvider =
    StreamProvider.family<List<AuthorPublicPlanItem>, String>((ref, userId) {
  final svc = ref.watch(sl.profileServiceProvider);
  return svc.fetchAuthorPublicPlansSWR(userId, limit: 10);
});

final publicProfileAggregatesSWRMetaProvider =
    StreamProvider.family<SwrSnapshot<UserStats>, String>((ref, userId) {
  final analytics = ref.watch(sl.analyticsServiceProvider);
  return analytics
      .getProfileAggregatesSWRWithMeta(
        weeks: kProfileActivityWeeks,
        limit: kProfileCompletedSessionsLimit,
        userId: userId,
      )
      .map(
        (snap) => SwrSnapshot<UserStats>(
          data: UserStats.fromAggregates(
            snap.data,
            weeks: kProfileActivityWeeks,
            sessionLimit: kProfileCompletedSessionsLimit,
          ),
          fromCache: snap.fromCache,
          isExpired: snap.isExpired,
          isOfflineFallback: snap.isOfflineFallback,
          savedAt: snap.savedAt,
          lastError: snap.lastError,
        ),
      );
});

final publicProfileAggregatesProvider =
    StreamProvider.family<UserStats, String>((ref, userId) async* {
  final metaAsync = ref.watch(publicProfileAggregatesSWRMetaProvider(userId));
  if (metaAsync.hasValue) {
    yield metaAsync.requireValue.data;
  } else if (metaAsync.hasError) {
    Error.throwWithStackTrace(
      metaAsync.error!,
      metaAsync.stackTrace ?? StackTrace.current,
    );
  } else {
    final snapshot =
        await ref.watch(publicProfileAggregatesSWRMetaProvider(userId).future);
    yield snapshot.data;
  }
});

final coachReviewsProvider =
    StreamProvider.family<CoachReviewListResponse, String>((ref, coachId) {
  final svc = ref.watch(sl.crmReviewsServiceProvider);
  return svc.getCoachReviewsSWR(coachId: coachId, limit: 100, offset: 0);
});
