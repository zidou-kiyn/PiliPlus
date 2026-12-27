import 'package:PiliPlus/utils/update.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only stable independent Android releases supply a build number', () {
    const release = {'tag_name': 'v2.2.2-zidou.5746'};
    expect(Update.androidBuild(release), 5746);
    expect(Update.androidBuild({...release, 'draft': true}), isNull);
    expect(Update.androidBuild({...release, 'prerelease': true}), isNull);
    expect(Update.androidBuild({'tag_name': '2.2.1-fork.2'}), isNull);
    expect(Update.androidBuild({'tag_name': 'v2.2.2-zidou.5746-dev'}), isNull);
  });
}
