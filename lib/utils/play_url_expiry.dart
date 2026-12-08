/// Tracks when the current play URLs stop working and whether a refresh is due.
///
/// Bilibili signs play URLs with a `deadline` roughly two hours out; past it
/// the CDN rejects new range requests and playback stalls as soon as the buffer
/// runs out. [PlayUrlExpiry] owns the three decisions the player needs:
///
///  * when the URLs are about to expire ([isExpired]),
///  * whether a refresh is allowed right now ([canRefresh]), which keeps a bad
///    device clock or a CDN that keeps handing out expired URLs from turning
///    into a refresh loop,
///  * how long to wait before trying again after a failure ([retryDelay]).
///
/// Plain functions and a clock parameter instead of timers keep it testable.
class PlayUrlExpiry {
  PlayUrlExpiry({DateTime Function()? clock})
    : _now = clock ?? DateTime.now;

  final DateTime Function() _now;

  /// Refresh this long before the deadline; the request itself takes time and
  /// the last seconds of an URL are useless anyway.
  static const margin = Duration(seconds: 30);

  /// Assumed lifetime when no URL carries a deadline: CDN proxies sometimes
  /// strip the query, and a refresh every 90 minutes still beats a stall.
  static const fallbackLifetime = Duration(minutes: 90);

  /// After a refresh produced URLs that already look expired (wrong device
  /// clock, CDN caching an old signature) skip further attempts for this long
  /// instead of asking again on the next position event.
  static const cooldown = Duration(minutes: 10);

  /// Waits between refresh attempts after a failure.
  static const retryDelays = [
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(seconds: 30),
  ];

  DateTime? _refreshAfter;
  DateTime? _nextRefreshAllowed;
  int _failedAttempts = 0;
  int _loadCount = 0;

  /// Incremented every [load]. Callers use it to tell whether a refresh really
  /// loaded new URLs instead of failing silently.
  int get loadCount => _loadCount;

  /// Wall-clock time the current URLs stop working, or `null` when nothing is
  /// loaded.
  DateTime? get refreshAfter => _refreshAfter;

  /// True while a loaded URL is past its usable lifetime.
  bool get isExpired {
    final deadline = _refreshAfter;
    return deadline != null && !_now().isBefore(deadline);
  }

  /// Whether a refresh may start now. False while cooling down after the
  /// server returned already-expired URLs, and while waiting out a retry delay.
  bool get canRefresh {
    final allowed = _nextRefreshAllowed;
    return allowed == null || !_now().isBefore(allowed);
  }

  /// How many refreshes failed in a row without a successful one in between.
  int get failedAttempts => _failedAttempts;

  /// Remembers the URLs that were just loaded: reads their deadline, or assumes
  /// [fallbackLifetime] when none is present.
  ///
  /// Returns `false` when the fresh URLs are already expired, which means the
  /// CDN or the device clock is off and refreshing again would only loop.
  bool load(Iterable<String?> urls) {
    _loadCount++;
    final now = _now();
    final deadline = _earliestDeadline(urls);
    if (deadline == null) {
      _refreshAfter = now.add(fallbackLifetime);
      _clearFailureState();
      return true;
    }
    final usableUntil = deadline.subtract(margin);
    if (!now.isBefore(usableUntil)) {
      _refreshAfter = usableUntil;
      _nextRefreshAllowed = now.add(cooldown);
      return false;
    }
    _refreshAfter = usableUntil;
    _clearFailureState();
    return true;
  }

  /// Records a failed refresh attempt and returns how long to wait before the
  /// next one, or `null` when the attempts are used up. Once they are, further
  /// refreshes wait for [cooldown] instead of hammering the server; the caller
  /// is expected to surface the failure to the user.
  Duration? fail() {
    final delay = _failedAttempts < retryDelays.length
        ? retryDelays[_failedAttempts]
        : null;
    _failedAttempts++;
    _nextRefreshAllowed = _now().add(delay ?? cooldown);
    return delay;
  }

  /// Called once a refresh finally worked, so the next failure starts its
  /// backoff from the shortest delay again.
  void succeeded() => _clearFailureState();

  /// Forgets everything, e.g. when the player is closed.
  void reset() {
    _refreshAfter = null;
    _nextRefreshAllowed = null;
    _failedAttempts = 0;
  }

  void _clearFailureState() {
    _failedAttempts = 0;
    _nextRefreshAllowed = null;
  }

  static DateTime? _earliestDeadline(Iterable<String?> urls) =>
      earliestDeadline(urls);

  /// Earliest expiry time of all play URLs found in [urls], or `null` when no
  /// URL carries one. Accepts plain URLs as well as `edl://` strings.
  static DateTime? earliestDeadline(Iterable<String?> urls) {
    int? min;
    for (final url in urls) {
      if (url == null || url.isEmpty) continue;
      for (final match in expiryRegex.allMatches(url)) {
        final value = int.parse(match.group(1)!);
        if (min == null || value < min) min = value;
      }
    }
    return min == null ? null : DateTime.fromMillisecondsSinceEpoch(min * 1000);
  }

  // `deadline=` on upos/mcdn URLs, `exp=` inside Akamai `hdnts`; either may be
  // percent-encoded when the URL is nested in a proxy query.
  static final RegExp expiryRegex = RegExp(
    r'(?:[?&=~]|%3F|%26|%3D|%7E)(?:deadline|exp)(?:=|%3D)(\d{9,11})\b',
    caseSensitive: false,
  );
}
