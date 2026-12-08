import 'package:PiliPlus/models/common/sponsor_block/server_item.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SponsorBlockServer.defaultOrder', () {
    const servers = [
      SponsorBlockServer(url: 'https://primary.example', role: 'primary'),
      SponsorBlockServer(url: 'https://mirror1.example'),
      SponsorBlockServer(url: 'https://mirror2.example'),
    ];

    test('tries the configured server first, then primaries, then mirrors', () {
      expect(
        SponsorBlockServer.defaultOrder(
          servers: servers,
          preferred: 'https://mirror1.example',
        ),
        [
          'https://mirror1.example',
          'https://primary.example',
          'https://mirror2.example',
        ],
      );
    });

    test('keeps a self-hosted server that is not in the list', () {
      expect(
        SponsorBlockServer.defaultOrder(
          servers: servers,
          preferred: 'https://self.hosted',
        ).first,
        'https://self.hosted',
      );
    });

    test('lists every node once', () {
      final order = SponsorBlockServer.defaultOrder(
        servers: [
          ...servers,
          const SponsorBlockServer(url: 'https://primary.example'),
        ],
        preferred: 'https://primary.example',
      );
      expect(order.length, 3);
      expect(order.toSet().length, 3);
    });

    test('works without a configured server', () {
      expect(
        SponsorBlockServer.defaultOrder(servers: servers),
        [
          'https://primary.example',
          'https://mirror1.example',
          'https://mirror2.example',
        ],
      );
    });
  });

  group('SponsorBlockServer.fromJson', () {
    test('reads a server list entry', () {
      final server = SponsorBlockServer.fromJson(const {
        'owner': 'BilibiliSponsorBlock',
        'url': 'https://bsb.prts.cc/',
        'role': 'primary',
        'region': 'SG',
        'mode': 'read-write',
        'provider': {'name': 'Re:BilibiliSponsorBlock', 'url': ''},
      });
      expect(server.url, 'https://bsb.prts.cc');
      expect(server.isPrimary, isTrue);
      expect(server.region, 'SG');
      expect(server.mode, 'read-write');
      expect(server.owner, 'BilibiliSponsorBlock');
    });

    test('defaults to a mirror with no region when fields are missing', () {
      final server = SponsorBlockServer.fromJson(const {
        'url': 'https://bsb.example',
      });
      expect(server.isPrimary, isFalse);
      expect(server.region, isEmpty);
      expect(server.isReadOnly, isFalse);
    });
  });

  group('bundled snapshot', () {
    test('starts with the default primary and has no duplicates', () {
      expect(SponsorBlockServer.bundled.first.url, 'https://bsb.prts.cc');
      expect(SponsorBlockServer.bundled.first.isPrimary, isTrue);
      final urls = SponsorBlockServer.bundled.map((i) => i.url).toList();
      expect(urls.toSet().length, urls.length);
      expect(urls.every((i) => i.startsWith('https://')), isTrue);
    });
  });
}
