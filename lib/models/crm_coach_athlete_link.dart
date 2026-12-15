class CoachAthleteLink {
  final int id;
  final String coachId;
  final String athleteId;
  final String status;
  final String settlementMode;
  final String? channelId;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? note;
  final DateTime? acceptedAt;
  final DateTime? activatedAt;
  final DateTime? expiresAt;
  final DateTime? endedAt;
  final String? endedReason;

  const CoachAthleteLink({
    required this.id,
    required this.coachId,
    required this.athleteId,
    required this.status,
    this.settlementMode = 'off_platform',
    this.channelId,
    required this.createdAt,
    required this.updatedAt,
    this.note,
    this.acceptedAt,
    this.activatedAt,
    this.expiresAt,
    this.endedAt,
    this.endedReason,
  });

  String get normalizedStatus => status.toLowerCase();
  bool get isOffPlatform => settlementMode.toLowerCase() == 'off_platform';
  bool get isPlatformManaged => !isOffPlatform;
  bool get isPending => normalizedStatus == 'pending';
  bool get isAccepted => normalizedStatus == 'accepted';
  bool get isActive => normalizedStatus == 'active';
  bool get isEnded => normalizedStatus == 'ended';
  bool get isDeclined => normalizedStatus == 'declined';
  bool get isCancelled => normalizedStatus == 'cancelled';
  bool get isExpired => normalizedStatus == 'expired';
  bool get isLive => isPending || isAccepted || isActive;
  bool get isReviewableStatus => isActive || isEnded;

  factory CoachAthleteLink.fromJson(Map<String, dynamic> json) {
    return CoachAthleteLink(
      id: json['id'] as int,
      coachId: json['coach_id']?.toString() ?? '',
      athleteId: json['athlete_id']?.toString() ?? '',
      status: json['status']?.toString() ?? 'pending',
      settlementMode: json['settlement_mode']?.toString() ?? 'off_platform',
      channelId: json['channel_id']?.toString(),
      createdAt:
          DateTime.tryParse(json['created_at']?.toString() ?? '') ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse(json['updated_at']?.toString() ?? '') ??
          DateTime.now(),
      note: json['note'] as String?,
      acceptedAt: json['accepted_at'] != null
          ? DateTime.tryParse(json['accepted_at'].toString())
          : null,
      activatedAt: json['activated_at'] != null
          ? DateTime.tryParse(json['activated_at'].toString())
          : null,
      expiresAt: json['expires_at'] != null
          ? DateTime.tryParse(json['expires_at'].toString())
          : null,
      endedAt: json['ended_at'] != null
          ? DateTime.tryParse(json['ended_at'].toString())
          : null,
      endedReason: json['ended_reason'] as String?,
    );
  }
}
