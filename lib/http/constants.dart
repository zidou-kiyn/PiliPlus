abstract final class HttpString {
  static const String baseUrl = 'https://www.bilibili.com';
  static const String apiBaseUrl = 'https://api.bilibili.com';
  static const String tUrl = 'https://api.vc.bilibili.com';
  static const String appBaseUrl = 'https://app.bilibili.com';
  static const String liveBaseUrl = 'https://api.live.bilibili.com';
  static const String liveTraceBaseUrl = 'https://live-trace.bilibili.com';
  static const String liveUrl = 'https://live.bilibili.com';
  static const String passBaseUrl = 'https://passport.bilibili.com';
  static const String messageBaseUrl = 'https://message.bilibili.com';
  static const String dynamicShareBaseUrl = 'https://t.bilibili.com';
  static const String opusBaseUrl = 'https://www.bilibili.com/opus';
  static const String spaceBaseUrl = 'https://space.bilibili.com';
  static const String accountBaseUrl = 'https://account.bilibili.com';
  static const String mallBaseUrl = 'https://mall.bilibili.com';

  static const String sponsorBlockBaseUrl = 'https://bsb.prts.cc';

  /// Community-maintained list of sponsor block servers.
  static const String sponsorBlockServerListUrl =
      'https://raw.githubusercontent.com/BilibiliSponsorBlock/server_list/main/data/servers.json';

  /// Servers the discontinued project used; stored settings may still point
  /// at them.
  static const Set<String> sponsorBlockLegacyHosts = {
    'www.bsbsb.top',
    'bsbsb.top',
    'api.bsbsb.top',
  };
}
