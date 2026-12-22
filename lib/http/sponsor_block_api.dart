// dart format width=200
abstract final class SponsorBlockApi {
  static const String server = 'https://bsb.prts.cc';
  static const String bsbUrl = 'https://github.com/BilibiliSponsorBlock/plugin';

  static const String serverListUrl = 'https://raw.githubusercontent.com/BilibiliSponsorBlock/server_list/main/data/servers.json';
  static const Set<String> legacyHosts = {'www.bsbsb.top', 'bsbsb.top', 'api.bsbsb.top'};

  static const String skipSegments = 'skipSegments';
  static const String voteOnSponsorTime = 'voteOnSponsorTime';
  static const String viewedVideoSponsorTime = 'viewedVideoSponsorTime';
  static const String portVideo = 'portVideo';

  static const String userInfo = 'userInfo';
  static const String ready = 'ready';
}
