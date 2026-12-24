/// Centralized cache group keys used for SWR persistence and invalidation.
abstract final class CacheGroups {
  static const String userProfile = 'user:profile';
  static String publicProfile(String userId) => 'public_profile:$userId';

  static const String plansActive = 'plans:active';
  static const String plansActiveWorkouts = 'plans:active_workouts';
  static const String plansActiveAnalytics = 'plans:active_analytics';
  static const String plansList = 'plans:list';
  static const String plansCatalog = 'plans:catalog';
  static const String plansDetail = 'plans:detail';
  static String planDetail(int planId) => 'plans:detail:$planId';
  static const String plansVariants = 'plans:variants';
  static String planVariants(int planId) => 'plans:variants:$planId';

  static const String workoutsList = 'workouts:list';
  static const String workoutsManual = 'workouts:manual';
  static const String workoutsDetail = 'workouts:detail';
  static String workoutDetail(int id) => 'workouts:detail:$id';
  static const String workoutsActivePlan = 'workouts:active_plan';
  static String workoutsActivePlanById(int appliedPlanId) =>
      'workouts:active_plan:$appliedPlanId';
  static const String workoutsHistory = 'workouts:history';
  static const String workoutsHistoryAll = 'workouts:history_all';
  static String workoutsHistoryById(int id) => 'workouts:history:$id';

  static const String sessionsAll = 'sessions:all';
  static String sessionsByWorkout(int workoutId) =>
      'sessions:workout:$workoutId';

  static const String exercisesCatalog = 'exercises:catalog';
  static String exerciseDetail(int id) => 'exercises:detail:$id';
  static const String muscles = 'exercises:muscles';

  static const String rpeTable = 'reference:rpe_table';

  static const String analytics = 'analytics:metrics';
  static const String profileAggregates = 'analytics:profile_aggregates';

  static const String userMaxes = 'user_maxes:list';
  static const String userMaxAnalysis = 'user_maxes:analysis';

  static String planMacros(int calendarPlanId) => 'macros:plan:$calendarPlanId';

  static const String nutritionSessions = 'nutrition:sessions';
  static String nutritionSession(String sessionId) =>
      'nutrition:session:$sessionId';
  static const String nutritionOverview = 'nutrition:overview';

  static const String myCoaches = 'coaching:my_coaches';
}
