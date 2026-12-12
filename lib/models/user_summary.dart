class UserSummary {
  final String userId;
  final String? displayName;
  final String? photoUrl;
  final bool isPublic;
  final DateTime createdAt;
  final DateTime? lastActiveAt;
  final bool? coachingEnabled;
  final String? tagline;
  final double? averageRating;
  final int? reviewCount;
  final List<String> specializations;
  final List<String> languages;
  final int? rateAmountMinor;
  final String rateCurrency;
  final bool billingReady;

  const UserSummary({
    required this.userId,
    required this.displayName,
    required this.photoUrl,
    required this.isPublic,
    required this.createdAt,
    required this.lastActiveAt,
    this.coachingEnabled,
    this.tagline,
    this.averageRating,
    this.reviewCount,
    this.specializations = const [],
    this.languages = const [],
    this.rateAmountMinor,
    this.rateCurrency = 'USD',
    this.billingReady = false,
  });

  factory UserSummary.fromJson(Map<String, dynamic> json) {
    return UserSummary(
      userId: json['user_id']?.toString() ?? '',
      displayName: json['display_name'] as String?,
      photoUrl: json['photo_url'] as String?,
      isPublic: json['is_public'] as bool? ?? true,
      createdAt:
          DateTime.tryParse(json['created_at']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      lastActiveAt: json['last_active_at'] != null
          ? DateTime.tryParse(json['last_active_at'].toString())
          : null,
      coachingEnabled: json['coaching_enabled'] as bool?,
      tagline: json['tagline'] as String?,
      averageRating: (json['average_rating'] as num?)?.toDouble(),
      reviewCount: json['review_count'] as int?,
      specializations:
          (json['specializations'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      languages:
          (json['languages'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      rateAmountMinor: json['rate_amount_minor'] as int?,
      rateCurrency: json['rate_currency']?.toString() ?? 'USD',
      billingReady: json['billing_ready'] as bool? ?? false,
    );
  }

  factory UserSummary.fromCatalogItem(Map<String, dynamic> json) {
    return UserSummary(
      userId: json['user_id']?.toString() ?? '',
      displayName: json['display_name'] as String?,
      photoUrl: json['photo_url'] as String?,
      isPublic: true,
      createdAt:
          DateTime.tryParse(json['last_active_at']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      lastActiveAt: json['last_active_at'] != null
          ? DateTime.tryParse(json['last_active_at'].toString())
          : null,
      coachingEnabled: true,
      tagline: json['tagline'] as String?,
      averageRating: (json['average_rating'] as num?)?.toDouble(),
      reviewCount: json['review_count'] as int? ?? 0,
      specializations:
          (json['specializations'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      languages:
          (json['languages'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      rateAmountMinor: json['rate_amount_minor'] as int?,
      rateCurrency: json['rate_currency']?.toString() ?? 'USD',
      billingReady: json['billing_ready'] as bool? ?? false,
    );
  }
}

class CoachCatalogFacet {
  final String value;
  final int count;

  const CoachCatalogFacet({required this.value, required this.count});

  factory CoachCatalogFacet.fromJson(Map<String, dynamic> json) {
    return CoachCatalogFacet(
      value: json['value']?.toString() ?? '',
      count: (json['count'] as num?)?.toInt() ?? 0,
    );
  }
}

class CoachCatalogResponse {
  final List<UserSummary> items;
  final int total;
  final int offset;
  final int limit;
  final Map<String, List<CoachCatalogFacet>> facets;

  const CoachCatalogResponse({
    required this.items,
    required this.total,
    required this.offset,
    required this.limit,
    this.facets = const {},
  });

  factory CoachCatalogResponse.fromJson(Map<String, dynamic> json) {
    final rawItems = (json['items'] as List<dynamic>? ?? const []);
    final rawFacets = (json['facets'] as Map<String, dynamic>? ?? const {});
    final parsedFacets = <String, List<CoachCatalogFacet>>{};
    rawFacets.forEach((key, value) {
      if (value is List) {
        parsedFacets[key] = value
            .whereType<Map<String, dynamic>>()
            .map(CoachCatalogFacet.fromJson)
            .toList();
      }
    });
    return CoachCatalogResponse(
      items: rawItems
          .whereType<Map<String, dynamic>>()
          .map(UserSummary.fromCatalogItem)
          .toList(),
      total: (json['total'] as num?)?.toInt() ?? rawItems.length,
      offset: (json['offset'] as num?)?.toInt() ?? 0,
      limit: (json['limit'] as num?)?.toInt() ?? rawItems.length,
      facets: parsedFacets,
    );
  }
}

class AuthorPublicPlanItem {
  final int planId;
  final String name;
  final int durationWeeks;
  final int uniqueAdopters;

  const AuthorPublicPlanItem({
    required this.planId,
    required this.name,
    required this.durationWeeks,
    required this.uniqueAdopters,
  });

  factory AuthorPublicPlanItem.fromJson(Map<String, dynamic> json) {
    return AuthorPublicPlanItem(
      planId: (json['plan_id'] as num?)?.toInt() ?? 0,
      name: json['name']?.toString() ?? '',
      durationWeeks: (json['duration_weeks'] as num?)?.toInt() ?? 0,
      uniqueAdopters: (json['unique_adopters'] as num?)?.toInt() ?? 0,
    );
  }
}
