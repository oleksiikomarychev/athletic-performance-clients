class AiLimits {
  final int chatMessagesPerMonth;
  final int planGenerationsPerMonth;
  final int massEditsPerMonth;
  final int avatarsPerMonth;

  const AiLimits({
    required this.chatMessagesPerMonth,
    required this.planGenerationsPerMonth,
    required this.massEditsPerMonth,
    required this.avatarsPerMonth,
  });

  factory AiLimits.fromJson(Map<String, dynamic> json) {
    return AiLimits(
      chatMessagesPerMonth: (json['chat_messages_per_month'] as num?)?.toInt() ?? 10,
      planGenerationsPerMonth: (json['plan_generations_per_month'] as num?)?.toInt() ?? 1,
      massEditsPerMonth: (json['mass_edits_per_month'] as num?)?.toInt() ?? 3,
      avatarsPerMonth: (json['avatars_per_month'] as num?)?.toInt() ?? 1,
    );
  }
}

class UserAppSubscriptionItem {
  final String productTier;
  final String provider;
  final String status;
  final bool isCurrentlyActive;
  final DateTime? currentPeriodStart;
  final DateTime? currentPeriodEnd;
  final DateTime? gracePeriodExpiresAt;

  const UserAppSubscriptionItem({
    required this.productTier,
    required this.provider,
    required this.status,
    required this.isCurrentlyActive,
    this.currentPeriodStart,
    this.currentPeriodEnd,
    this.gracePeriodExpiresAt,
  });

  factory UserAppSubscriptionItem.fromJson(Map<String, dynamic> json) {
    return UserAppSubscriptionItem(
      productTier: json['product_tier']?.toString() ?? '',
      provider: json['provider']?.toString() ?? '',
      status: json['status']?.toString() ?? 'expired',
      isCurrentlyActive: json['is_currently_active'] as bool? ?? false,
      currentPeriodStart: json['current_period_start'] != null
          ? DateTime.tryParse(json['current_period_start'].toString())
          : null,
      currentPeriodEnd: json['current_period_end'] != null
          ? DateTime.tryParse(json['current_period_end'].toString())
          : null,
      gracePeriodExpiresAt: json['grace_period_expires_at'] != null
          ? DateTime.tryParse(json['grace_period_expires_at'].toString())
          : null,
    );
  }
}

class AppEntitlementSnapshot {
  final String userId;
  final String coachPlan; // free | coach_pro
  final int? maxActiveAthletes; // 3 for free, null for unlimited
  final String aiPlan; // free | ai_subscribe | coach_pro
  final bool hasUnlimitedAi;
  final AiLimits freeAiLimits;
  final AiLimits paidAiFairUseLimits;
  final List<UserAppSubscriptionItem> subscriptions;

  const AppEntitlementSnapshot({
    required this.userId,
    required this.coachPlan,
    required this.maxActiveAthletes,
    required this.aiPlan,
    required this.hasUnlimitedAi,
    required this.freeAiLimits,
    required this.paidAiFairUseLimits,
    this.subscriptions = const [],
  });

  bool get isCoachPro => coachPlan == 'coach_pro';
  bool get hasAiSubscribe => aiPlan == 'ai_subscribe' || aiPlan == 'coach_pro';

  factory AppEntitlementSnapshot.fromJson(Map<String, dynamic> json) {
    final rawSubs = (json['subscriptions'] as List<dynamic>?) ?? const [];
    return AppEntitlementSnapshot(
      userId: json['user_id']?.toString() ?? '',
      coachPlan: json['coach_plan']?.toString() ?? 'free',
      maxActiveAthletes: (json['max_active_athletes'] as num?)?.toInt(),
      aiPlan: json['ai_plan']?.toString() ?? 'free',
      hasUnlimitedAi: json['has_unlimited_ai'] as bool? ?? false,
      freeAiLimits: AiLimits.fromJson(
        json['free_ai_limits'] is Map
            ? Map<String, dynamic>.from(json['free_ai_limits'] as Map)
            : const <String, dynamic>{},
      ),
      paidAiFairUseLimits: AiLimits.fromJson(
        json['paid_ai_fair_use_limits'] is Map
            ? Map<String, dynamic>.from(json['paid_ai_fair_use_limits'] as Map)
            : const <String, dynamic>{},
      ),
      subscriptions: rawSubs
          .whereType<Map<String, dynamic>>()
          .map(UserAppSubscriptionItem.fromJson)
          .toList(),
    );
  }
}
