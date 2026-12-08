import 'package:PiliPlus/utils/play_url_expiry.dart';
import 'package:flutter_test/flutter_test.dart';

/// Clock the test can move forward on demand.
class _Clock {
  DateTime now = DateTime.fromMillisecondsSinceEpoch(1800000000 * 1000);
  void advance(Duration by) => now = now.add(by);
}

String _urlAt(int deadlineEpochSeconds) =>
    'https://upos-sz-mirrorcos.bilivideo.com/upgcxcode/01/video.m4s'
    '?e=ig8euxZM&uipk=5&deadline=$deadlineEpochSeconds&gen=playurlv3';

void main() {
  late _Clock clock;
  late PlayUrlExpiry expiry;

  setUp(() {
    clock = _Clock();
    expiry = PlayUrlExpiry(clock: () => clock.now);
  });

  group('deadline', () {
    test('is not expired before the deadline minus the margin', () {
      final deadline = clock.now.add(const Duration(hours: 2));
      expect(expiry.load([_urlAt(deadline.millisecondsSinceEpoch ~/ 1000)]),
          isTrue);
      expect(expiry.isExpired, isFalse);
    });

    test('is expired once the margin is reached', () {
      final deadline = clock.now.add(const Duration(hours: 2));
      expiry.load([_urlAt(deadline.millisecondsSinceEpoch ~/ 1000)]);

      clock.advance(const Duration(hours: 2) - PlayUrlExpiry.margin);
      expect(expiry.isExpired, isTrue);
    });

    test('uses the earliest of several urls', () {
      final late = clock.now.add(const Duration(hours: 3));
      final early = clock.now.add(const Duration(minutes: 40));
      expiry.load([
        _urlAt(late.millisecondsSinceEpoch ~/ 1000),
        _urlAt(early.millisecondsSinceEpoch ~/ 1000),
      ]);

      clock.advance(const Duration(minutes: 40));
      expect(expiry.isExpired, isTrue);
    });
  });

  group('fallback without a deadline', () {
    test('assumes the fallback lifetime', () {
      expect(expiry.load(['https://example.com/audio.m4s']), isTrue);
      expect(expiry.isExpired, isFalse);

      clock.advance(PlayUrlExpiry.fallbackLifetime);
      expect(expiry.isExpired, isTrue);
    });

    test('treats empty input like a missing deadline', () {
      expect(expiry.load([null, '']), isTrue);
      expect(expiry.refreshAfter, isNotNull);
    });
  });

  group('already expired urls', () {
    test('cools down instead of refreshing again immediately', () {
      final past = clock.now.subtract(const Duration(minutes: 5));
      expect(expiry.load([_urlAt(past.millisecondsSinceEpoch ~/ 1000)]),
          isFalse);
      expect(expiry.canRefresh, isFalse);

      clock.advance(PlayUrlExpiry.cooldown);
      expect(expiry.canRefresh, isTrue);
    });
  });

  group('retry backoff', () {
    test('walks the delays and then waits out the cooldown', () {
      expect(expiry.canRefresh, isTrue);

      for (final delay in PlayUrlExpiry.retryDelays) {
        expect(expiry.fail(), delay);
        expect(expiry.canRefresh, isFalse);
        clock.advance(delay);
        expect(expiry.canRefresh, isTrue);
      }

      expect(expiry.fail(), isNull);
      expect(expiry.canRefresh, isFalse);
      clock.advance(PlayUrlExpiry.cooldown);
      expect(expiry.canRefresh, isTrue);
      expect(expiry.failedAttempts, PlayUrlExpiry.retryDelays.length + 1);
    });

    test('a success resets the backoff', () {
      expiry.fail();
      expiry.fail();
      expiry.succeeded();
      expect(expiry.failedAttempts, 0);
      expect(expiry.fail(), PlayUrlExpiry.retryDelays.first);
    });
  });

  group('loadCount', () {
    test('counts loads so callers can tell a refresh happened', () {
      final before = expiry.loadCount;
      expiry.load(['https://example.com/a.m4s']);
      expect(expiry.loadCount, before + 1);
    });
  });

  group('reset', () {
    test('forgets the deadline and any pending wait', () {
      expiry.load(['https://example.com/a.m4s']);
      expiry.fail();
      expiry.reset();
      expect(expiry.refreshAfter, isNull);
      expect(expiry.isExpired, isFalse);
      expect(expiry.canRefresh, isTrue);
      expect(expiry.failedAttempts, 0);
    });
  });
}
