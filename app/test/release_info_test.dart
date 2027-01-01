import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/services.dart';

typedef _Data = Map<String, dynamic>;
const _repo = 'heyeqi516-web/Ledgerlens-App';
const _page = 'https://github.com/$_repo/releases/tag/v1.1.2';
const _mib = 1024 * 1024;
final _sha = '12ab' * 16;

_Data _asset({String repo = _repo, String tag = 'v1.1.2'}) {
  final name = 'Ledgerlens-${tag.replaceFirst('v', '')}.apk';
  return {
    'name': name,
    'size': 44 * _mib,
    'state': 'uploaded',
    'digest': 'sha256:$_sha',
    'browser_download_url':
        'https://github.com/$repo/releases/download/$tag/$name',
  };
}

_Data _data() => {
  'tag_name': 'v1.1.2',
  'draft': false,
  'prerelease': false,
  'html_url': 'https://example.org/never-open',
  'assets': [_asset()],
};

Future<LedgerRelease> _read(_Data fields, {String repo = _repo}) =>
    OnlineServices(
      {},
      transport: (u, h, b) async => {..._data(), ...fields},
    ).latestRelease(repo, once: true);

void main() {
  final failure = throwsA(isA<ServiceFailure>());
  test(
    'manual check contacts GitHub once and leaves automatic checks disabled',
    () async {
      final requests = <Uri>[];
      final service = OnlineServices(
        {},
        transport: (u, h, b) async {
          expect(h, isEmpty);
          expect(b, isNull);
          requests.add(u);
          return _data();
        },
      );
      await expectLater(service.latestRelease(_repo), failure);
      await expectLater(
        service.latestRelease('other/../repo', once: true),
        failure,
      );
      expect(requests, isEmpty);
      final metadata = await service.latestRelease(_repo, once: true);
      expect(metadata.url, _page);
      expect(metadata.version, 'v1.1.2');
      expect(metadata.repo, _repo);
      expect(
        requests.single.toString(),
        'https://api.github.com/repos/$_repo/releases/latest',
      );
      expect(service.enabled(Online.updates), isFalse);
      service.setAllowed(Online.updates, true);
      expect(await service.latest(_repo), (version: 'v1.1.2', url: _page));
      final gate = Completer<_Data>();
      final pending = OnlineServices({}, transport: (u, h, b) => gate.future);
      final request = pending.latestRelease(_repo, once: true);
      pending.setAllowed(Online.updates, false);
      gate.complete(_data());
      await expectLater(request, throwsA(isA<ServiceCancelled>()));
    },
  );
  test('drafts, previews and unsafe tags are not offered', () async {
    for (final invalid in <_Data>[
      {'draft': true},
      {'prerelease': true},
      {'draft': null},
      {'prerelease': 'false'},
      for (final tag in [null, 45, 'v1.1.2-rc.1', 'v1.1.2/../x', 'v1.1.2?u=3'])
        {'tag_name': tag},
    ]) {
      await expectLater(_read(invalid), failure);
    }
  });
  test('summary takes three real changes, drops decoration and never follows links', () async {
    final r = await _read({
      'body': '''# Ledger v1.1.2
简要说明
### 下载
Ledger-1.1.2.apk
### 更新
![截图](https://example.org/a)
[下载](https://example.org/b)
<!-- test -->
- **识别更快**
- 改进 [搜索](https://example.org/c)
- <b>修复闪退</b>
- 第四条''',
    });
    expect(r.notes, '识别更快\n改进 搜索\n修复闪退');
    expect((await _read({'body': null})).notes, isEmpty);
    expect(
      (await _read({
        'body':
            '## Ledger 1.0.0\r\n1. 旧版说明\r\nhttps://example.org\r\n### 校验\r\nSHA256: $_sha',
      })).notes,
      '旧版说明',
    );
    final long = (await _read({'body': '🥕精简' * 1000})).notes;
    expect(long.runes.length, 72);
    expect(long.endsWith('…'), isTrue);
  });
  test('only the unique uploaded APK for the canonical repository and tag is offered', () async {
    final other = [
      {'name': 'Ledger-source.zip'},
      {'name': 'Ledger-voice.zip'},
      {'name': 'Ledger-1.1.1.apk'},
    ];
    for (final size in [_mib, 256 * _mib]) {
      final release = await _read({
        'assets': [
          ...other,
          {..._asset(), 'size': size},
        ],
      });
      expect(release.apk!.toJson(), {
        'name': 'Ledgerlens-1.1.2.apk',
        'size': size,
        'sha256': _sha,
      });
    }
    final uri = _asset()['browser_download_url'] as String;
    for (final assets in [
      null,
      'invalid',
      other,
      [_asset(), _asset()],
      for (final changes in <_Data>[
        {'name': 'Ledger-1.1.2.apk.zip'},
        {'name': 'Ledger-1.1.2.apk'},
        {'state': 'new'},
        for (final size in [
          null,
          _mib - 1,
          256 * _mib + 1,
          1048576.0,
          '1048576',
        ])
          {'size': size},
        for (final hash in [
          null,
          'sha1:$_sha',
          'sha256:${_sha.toUpperCase()}',
          'sha256:${_sha}f',
          'sha256:${'z' * 64}',
        ])
          {'digest': hash},
        for (final link in [
          null,
          '$uri?a=2',
          uri.replaceFirst('github.com', 'github.com.example.org'),
          uri.replaceFirst('v1.1.2', 'v1.1.1'),
        ])
          {'browser_download_url': link},
      ])
        [
          {..._asset(), ...changes},
        ],
    ]) {
      final r = await _read({'assets': assets});
      expect(r.apk, isNull, reason: assets.toString());
      expect(r.url, _page);
    }
    for (final tag in ['1.1.2', 'v01.1.2', 'v1.01.2', 'v1.1.02']) {
      expect(
        (await _read({
          'tag_name': tag,
          'assets': [_asset(tag: tag)],
        })).apk,
        isNull,
      );
    }
    const fork = 'Sierror0908/Ledger';
    final clone = await _read({
      'assets': [_asset(repo: fork, tag: 'v1.1.2')],
    }, repo: fork);
    expect(clone.apk, isNull);
    expect(clone.url, 'https://github.com/$fork/releases/tag/v1.1.2');
  });
  test('cache validates coordinates and every APK field, always rebuilds release URL', () async {
    final original = await _read({'body': '改进语音识别'});
    final saved = jsonDecode(jsonEncode(original.toJson())) as _Data;
    saved['url'] = 'https://example.org/never-open';
    final restored = LedgerRelease.fromJson(saved)!;
    expect(restored.url, _page);
    expect(restored.toJson(), original.toJson());
    for (final invalid in <_Data>[
      {'repo': 'a/../b'},
      {'version': 'v1.1.2-dev'},
      {'notes': true},
      {'draft': true},
      {'prerelease': true},
    ]) {
      expect(LedgerRelease.fromJson({...saved, ...invalid}), isNull);
    }
    for (final fields in <_Data>[
      {'repo': 'other/Ledger'},
      {'version': 'v2.0.1'},
      {'apk': 'bad'},
      for (final changes in <_Data>[
        {'name': 'Ledger.apk'},
        {'sha256': _sha.toUpperCase()},
        {'size': 0},
        {'size': 257 * _mib},
      ])
        {
          'apk': {...original.apk!.toJson(), ...changes},
        },
    ]) {
      expect(LedgerRelease.fromJson({...saved, ...fields})!.apk, isNull);
    }
  });
}
