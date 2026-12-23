import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/utils/fcm_notification_route.dart';

void main() {
  test('valid medicine, dose, and appointment payloads route safely', () {
    expect(
      parseFcmNotificationRoute({
        'uid': 'user-a',
        'type': 'medicine',
        'recordId': 'medicine-1',
      }, currentUid: 'user-a')?.type,
      FcmNotificationRouteType.medicine,
    );
    final dose = parseFcmNotificationRoute({
      'uid': 'user-a',
      'type': 'dose',
      'recordId': 'dose-1',
      'medicineId': 'medicine-1',
    }, currentUid: 'user-a');
    expect(dose?.type, FcmNotificationRouteType.dose);
    expect(dose?.medicineId, 'medicine-1');
    expect(
      parseFcmNotificationRoute({
        'uid': 'user-a',
        'type': 'appointment',
        'recordId': 'appointment-1',
      }, currentUid: 'user-a')?.type,
      FcmNotificationRouteType.appointment,
    );
  });

  test('removed sharing notification types are ignored', () {
    expect(
      parseFcmNotificationRoute({
        'uid': 'user-a',
        'type': 'caregiver',
        'recordId': 'relationship-1',
      }, currentUid: 'user-a'),
      isNull,
    );
  });

  test('malformed and unauthorized payloads are rejected', () {
    expect(
      parseFcmNotificationRoute({
        'uid': 'user-b',
        'type': 'medicine',
        'recordId': 'medicine-1',
      }, currentUid: 'user-a'),
      isNull,
    );
    expect(
      parseFcmNotificationRoute({
        'uid': 'user-a',
        'type': 'dose',
        'recordId': 'dose-1',
      }, currentUid: 'user-a'),
      isNull,
    );
    expect(
      parseFcmNotificationRoute({
        'uid': 'user-a',
        'type': 'unknown',
        'recordId': 'record',
      }, currentUid: 'user-a'),
      isNull,
    );
  });

  test('account switching cannot route an old account payload', () {
    expect(
      parseFcmNotificationRoute({
        'uid': 'user-a',
        'type': 'appointment',
        'recordId': 'appointment-1',
      }, currentUid: 'user-b'),
      isNull,
    );
  });

  test('cold-start and opened-app duplicate routes are handled once', () {
    final deduplicator = FcmNotificationRouteDeduplicator();
    final route = parseFcmNotificationRoute({
      'uid': 'user-a',
      'type': 'medicine',
      'recordId': 'medicine-1',
    }, currentUid: 'user-a')!;

    expect(deduplicator.shouldHandle(route), isTrue);
    expect(deduplicator.shouldHandle(route), isFalse);
  });
}
