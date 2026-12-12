import 'package:flutter_test/flutter_test.dart';
import 'package:workout_app/models/crm_coach_athlete_link.dart';
import 'package:workout_app/models/user_profile.dart';
import 'package:workout_app/models/user_summary.dart';

void main() {
  group('CoachAthleteLink marketplace contract', () {
    test('parses accepted_at, expires_at and status helpers', () {
      final link = CoachAthleteLink.fromJson({
        'id': 42,
        'coach_id': 'coach_1',
        'athlete_id': 'athlete_1',
        'status': 'accepted',
        'channel_id': 'chan_123',
        'created_at': '2026-12-12T10:00:00Z',
        'updated_at': '2026-12-12T10:05:00Z',
        'accepted_at': '2026-12-12T10:05:00Z',
        'expires_at': '2026-12-15T10:05:00Z',
        'note': 'Ready for strength block',
      });

      expect(link.id, 42);
      expect(link.isAccepted, isTrue);
      expect(link.isLive, isTrue);
      expect(link.isReviewableStatus, isFalse);
      expect(link.acceptedAt, isNotNull);
      expect(link.expiresAt, isNotNull);
    });

    test('ended link is reviewable and not live', () {
      final link = CoachAthleteLink.fromJson({
        'id': 43,
        'coach_id': 'coach_1',
        'athlete_id': 'athlete_1',
        'status': 'ended',
        'created_at': '2026-12-01T10:00:00Z',
        'updated_at': '2026-12-12T10:00:00Z',
        'ended_at': '2026-12-12T10:00:00Z',
      });

      expect(link.isEnded, isTrue);
      expect(link.isLive, isFalse);
      expect(link.isReviewableStatus, isTrue);
    });
  });

  group('UserProfile public projection & settings', () {
    test('defaults training_data_public to true and supports false', () {
      final defaultSettings = UserSettings.fromJson(const {});
      expect(defaultSettings.trainingDataPublic, isTrue);

      final hiddenSettings = UserSettings.fromJson({
        'training_data_public': false,
      });
      expect(hiddenSettings.trainingDataPublic, isFalse);
      expect(hiddenSettings.toJson()['training_data_public'], isFalse);
    });

    test('parses public CoachingProfile without stripe_connect_account_id', () {
      final coaching = CoachingProfile.fromJson({
        'enabled': true,
        'tagline': 'Powerlifting & RPE',
        'specializations': ['powerlifting', 'strength'],
        'languages': ['en', 'uk'],
        'rate_plan': {'amount_minor': 7500},
        'rate_currency': 'USD',
        'billing_ready': true,
        'average_rating': 4.9,
        'review_count': 12,
      });

      expect(coaching.enabled, isTrue);
      expect(coaching.billingReady, isTrue);
      expect(coaching.stripeConnectAccountId, isNull);
      expect(coaching.rateCurrency, 'USD');
      expect(coaching.ratePlan?.amountMinor, 7500);
    });
  });

  group('CoachCatalogResponse & AuthorPublicPlanItem', () {
    test('parses catalog items and facets', () {
      final catalog = CoachCatalogResponse.fromJson({
        'items': [
          {
            'user_id': 'coach_9',
            'display_name': 'Coach Alex',
            'tagline': 'Strength specialist',
            'specializations': ['strength'],
            'languages': ['en'],
            'rate_amount_minor': 5000,
            'rate_currency': 'USD',
            'billing_ready': true,
            'average_rating': 4.8,
            'review_count': 5,
          },
        ],
        'total': 1,
        'offset': 0,
        'limit': 20,
        'facets': {
          'specializations': [
            {'value': 'strength', 'count': 1},
          ],
          'languages': [
            {'value': 'en', 'count': 1},
          ],
        },
      });

      expect(catalog.total, 1);
      expect(catalog.items.length, 1);
      expect(catalog.items.first.coachingEnabled, isTrue);
      expect(catalog.items.first.tagline, 'Strength specialist');
      expect(catalog.items.first.rateCurrency, 'USD');
      expect(catalog.facets['specializations']?.first.value, 'strength');
    });

    test('parses AuthorPublicPlanItem', () {
      final item = AuthorPublicPlanItem.fromJson({
        'plan_id': 77,
        'name': '12-Week Hypertrophy',
        'duration_weeks': 12,
        'unique_adopters': 34,
      });
      expect(item.planId, 77);
      expect(item.name, '12-Week Hypertrophy');
      expect(item.durationWeeks, 12);
      expect(item.uniqueAdopters, 34);
    });
  });
}
