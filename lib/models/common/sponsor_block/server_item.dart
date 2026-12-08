/// One entry of BilibiliSponsorBlock's public server list
/// (`data/servers.json` in the `BilibiliSponsorBlock/server_list` repo).
class SponsorBlockServer {
  const SponsorBlockServer({
    required this.url,
    this.role = 'mirror',
    this.region = '',
    this.mode = '',
    this.owner = '',
  });

  /// Address the client talks to, without a trailing slash.
  final String url;

  /// `primary` for the servers that hold the data, `mirror` for the others.
  final String role;

  /// Region or network the node runs on, for display only.
  final String region;

  /// `read-write`, `upstream-first` or `read-only`. Writing votes and new
  /// segments only works on a writable node.
  final String mode;

  final String owner;

  bool get isPrimary => role == 'primary';
  bool get isReadOnly => mode == 'read-only';

  factory SponsorBlockServer.fromJson(Map<String, dynamic> json) =>
      SponsorBlockServer(
        url: _normalizeUrl(json['url'] as String? ?? ''),
        role: json['role'] as String? ?? 'mirror',
        region: json['region'] as String? ?? '',
        mode: json['mode'] as String? ?? '',
        owner: json['owner'] as String? ?? '',
      );

  /// Snapshot of the official list, used until the list can be refreshed and
  /// whenever refreshing fails. Keep in sync with
  /// https://raw.githubusercontent.com/BilibiliSponsorBlock/server_list/main/data/servers.json
  ///
  /// https://bsb.prts.cc is the maintained default; the primary entry is tried
  /// first by [defaultOrder].
  static const List<SponsorBlockServer> bundled = [
    SponsorBlockServer(
      url: 'https://bsb.prts.cc',
      role: 'primary',
      region: 'SG',
      mode: 'read-write',
      owner: 'BilibiliSponsorBlock',
    ),
    SponsorBlockServer(
      url: 'https://bsb.mugendaimewtype.com',
      role: 'primary',
      region: 'Cloudflare',
      mode: 'read-write',
      owner: 'BilibiliSponsorBlock',
    ),
    SponsorBlockServer(url: 'https://120-25-171-215.sslip.io', region: 'CN-GZ', mode: 'upstream-first', owner: 'RAINighty'),
    SponsorBlockServer(url: 'https://bsb.958008.xyz', region: 'Cloudflare', mode: 'read-write', owner: 'nord-mirror-node'),
    SponsorBlockServer(url: 'https://bsb.nekoha149.dpdns.org', region: 'HK', mode: 'read-write', owner: 'Nekoha149'),
    SponsorBlockServer(url: 'https://bsb.yqu.moe', region: 'TW', mode: 'read-write', owner: 'Pzufhegfe'),
    SponsorBlockServer(url: 'https://bsb.9612306.xyz', region: 'Cloudflare', mode: 'upstream-first', owner: 'lanyi233'),
    SponsorBlockServer(url: 'https://eo.bsb.9612306.xyz', region: 'EdgeOne', mode: 'upstream-first', owner: 'lanyi233'),
    SponsorBlockServer(url: 'https://bsb.nkbe.top', region: 'EdgeOne', mode: 'upstream-first'),
    SponsorBlockServer(url: 'https://bsb.moemc.eu.org', region: 'Cloudflare', mode: 'read-write'),
    SponsorBlockServer(url: 'https://bili.vps-hz2-ali.wzjer.com', region: 'CN', mode: 'upstream-first'),
    SponsorBlockServer(url: 'https://bsb.0doo.dev', region: 'Cloudflare', mode: 'upstream-first'),
  ];

  static String _normalizeUrl(String url) {
    var value = url.trim();
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  /// Candidates to try in order: [preferred] first (when it is a known node),
  /// then the remaining primary servers, then the mirrors. Keeps the request
  /// budget and reaches the data holders before the mirrors.
  ///
  /// [preferred] may be any address, including a self-hosted one that is not
  /// in the list; it is always tried first.
  static List<String> defaultOrder({
    required List<SponsorBlockServer> servers,
    String? preferred,
  }) {
    final order = <String>[];
    final preferredUrl = _normalizeUrl(preferred ?? '');
    if (preferredUrl.isNotEmpty) order.add(preferredUrl);
    void add(SponsorBlockServer server) {
      if (!order.contains(server.url)) order.add(server.url);
    }

    for (final server in servers) {
      if (server.isPrimary) add(server);
    }
    for (final server in servers) {
      if (!server.isPrimary) add(server);
    }
    return order;
  }
}
