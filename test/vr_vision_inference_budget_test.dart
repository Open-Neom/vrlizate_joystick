import 'package:flutter_test/flutter_test.dart';
import 'package:vrlizate_joystick/domain/services/vr_vision_inference_budget.dart';

void main() {
  test('mixed requests keep one slot and match 15 Hz hand input', () {
    final schedule = VrVisionInferenceSchedule();
    int frames = 0, heavy = 0;
    for (var i = 0; i < 300; i++) {
      final us = (i * 1000000 / 30).round();
      final request = schedule.tryStart(
        us,
        hands: true,
        pose: true,
        marker: true,
      );
      if (request == null) continue;
      expect(request.hands, isTrue);
      expect(request.pose, request.marker);
      frames++;
      if (request.pose) heavy++;
      expect(
        schedule.tryStart(us + 1, hands: false, pose: true, marker: false),
        isNull,
      );
      schedule.recordCompletion(
        startedUs: us,
        finishedUs: us + (request.pose ? 35000 : 10000),
        handPresent: true,
        bodyOrMarkerPresent: true,
      );
    }
    expect(frames, 150);
    expect(heavy, 19);
  });

  test('slow joint requests and heat constrain both detector clocks', () {
    final schedule = VrVisionInferenceSchedule();
    bool start(int us) =>
        schedule.tryStart(us, hands: true, pose: true, marker: false) != null;
    expect(start(0), isTrue);
    schedule.recordCompletion(
      startedUs: 0,
      finishedUs: 80000,
      handPresent: true,
      bodyOrMarkerPresent: true,
    );
    expect(start(100000), isFalse);
    expect(start(133333), isTrue);
    schedule.deferFor(140000, retryAfterUs: 3000000);
    schedule.reset();
    expect(start(3140000), isFalse); // Still in flight.
    schedule.recordCompletion(
      startedUs: 133333,
      finishedUs: 140000,
      handPresent: false,
      bodyOrMarkerPresent: false,
    );
    expect(start(3139999), isFalse);
    expect(
      schedule.tryStart(3139999, hands: false, pose: true, marker: false),
      isNull,
    );
    expect(start(3140000), isTrue);
  });

  test('thermal defer survives completion and exceeds normal cadence', () {
    final budget = VrVisionInferenceBudget();
    budget.tryStart(0);
    budget.deferFor(1000, retryAfterUs: 2000000);
    budget.recordCompletion(
      startedUs: 0,
      finishedUs: 1000,
      confirmedBody: false,
    );
    expect(budget.intervalUs, 2000000);
    expect(budget.tryStart(2000000), isFalse);
    expect(budget.tryStart(2001000), isTrue);
    budget.reset();
    budget.recordCompletion(
      startedUs: 2001000,
      finishedUs: 2002000,
      confirmedBody: false,
    );
    expect(budget.intervalUs, 1000000);
    expect(budget.tryStart(2002000), isTrue);
  });
  test('starts at one-Hz search and never queues while work is inflight', () {
    final budget = VrVisionInferenceBudget();
    expect(budget.tryStart(0), isTrue);
    expect(budget.tryStart(900000), isFalse);
    budget.recordCompletion(
      startedUs: 0,
      finishedUs: 60000,
      confirmedBody: false,
    );
    expect(budget.intervalUs, 1000000);
    expect(budget.tryStart(999999), isFalse);
    expect(budget.tryStart(1000000), isTrue);
  });

  test(
    'confirmed proposals can reach two Hz, latency increases the interval',
    () {
      final budget = VrVisionInferenceBudget();
      budget.tryStart(0);
      budget.recordCompletion(
        startedUs: 0,
        finishedUs: 60000,
        confirmedBody: true,
      );
      expect(budget.intervalUs, 500000);
      expect(budget.tryStart(500000), isTrue);
      budget.recordCompletion(
        startedUs: 500000,
        finishedUs: 680000,
        confirmedBody: true,
      );
      expect(budget.intervalUs, 1200000);
      expect(budget.effectiveMaxHz, lessThan(1));
      expect(budget.tryStart(1699999), isFalse);
      expect(budget.tryStart(1700000), isTrue);
    },
  );

  test(
    'reset preserves the active slot and ignores its stale completion cost',
    () {
      final budget = VrVisionInferenceBudget();
      budget.tryStart(0);
      budget.reset();
      expect(budget.tryStart(1000000), isFalse);
      budget.recordCompletion(
        startedUs: 0,
        finishedUs: 1000000,
        confirmedBody: true,
      );
      expect(budget.isInFlight, isFalse);
      expect(budget.intervalUs, 1000000);
      expect(budget.tryStart(1000000), isTrue);
    },
  );

  test(
    'slow work backs off to bounded interval; unrelated completions cannot unlock',
    () {
      final budget = VrVisionInferenceBudget();
      budget.tryStart(0);
      budget.recordCompletion(
        startedUs: 7,
        finishedUs: 900000,
        confirmedBody: false,
      );
      expect(budget.isInFlight, isTrue);
      budget.recordCompletion(
        startedUs: 0,
        finishedUs: 900000,
        confirmedBody: false,
      );
      expect(budget.intervalUs, 1500000);
      expect(budget.tryStart(1499999), isFalse);
      expect(budget.tryStart(1500000), isTrue);
    },
  );

  test(
    'handTracking preset runs at ~30 Hz when hands are active and ~15 Hz searching',
    () {
      final budget = VrVisionInferenceBudget.handTracking();
      expect(budget.intervalUs, 66000);
      expect(budget.tryStart(0), isTrue);
      // Fast 10 ms native MediaPipe VIDEO frame -> unlocks 33 ms (~30 Hz) cadence.
      budget.recordCompletion(
        startedUs: 0,
        finishedUs: 10000,
        confirmedBody: true,
      );
      expect(budget.intervalUs, 33000);
      expect(budget.effectiveMaxHz, greaterThan(29.0));
      expect(budget.tryStart(32999), isFalse);
      expect(budget.tryStart(33000), isTrue);

      // Slow frame backs off gracefully without exceeding maxIntervalUs (180 ms).
      budget.recordCompletion(
        startedUs: 33000,
        finishedUs: 190000,
        confirmedBody: false,
      );
      expect(budget.intervalUs, 180000);
    },
  );
}
