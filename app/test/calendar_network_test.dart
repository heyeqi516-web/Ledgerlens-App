import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show Overview, device;
import 'package:ledger/services.dart';

import 'bills_test.dart' show by;
import 'overview_test.dart' show boot;

Future<void> animate(WidgetTester t, [int ms = 540]) async {
  await t.pump();
  await t.pump(Duration(milliseconds: ms));
  await t.pump();
}

Future<void> hit(WidgetTester t, Finder f) async {
  if (f.hitTestable().evaluate().isEmpty) {
    await t.ensureVisible(f);
    await animate(t);
  }
  await t.tap(f);
  await animate(t);
}

List<String> useSettings({bool saving = false}) {
  final calls = <String>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(device, (call) async {
    calls.add(call.method);
    return switch (call.method) {
      'powerSave' => saving,
      'openAppSettings' => true,
      _ => null,
    };
  });
  addTearDown(() => messenger.setMockMethodCallHandler(device, null));
  return calls;
}

// An in-memory GET transport below the real request, validation, UI and
// caching layers. Unexpected requests fail here and cannot reach a network.
class _FakeGet implements HttpClient {
  _FakeGet(this.answer);
  final Future<Json> Function(Uri) answer;
  final requests = <Uri>[];
  @override
  Duration? connectionTimeout;
  @override
  String? userAgent;
  @override
  void close({bool force = false}) {}
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    expect(method, 'GET');
    requests.add(url);
    return _Request(answer(url));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Headers implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Request implements HttpClientRequest {
  _Request(this.reply);
  final Future<Json> reply;
  @override
  final headers = _Headers();
  @override
  bool followRedirects = true;
  @override
  Future<HttpClientResponse> close() async => _Response(await reply);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Response extends StreamView<List<int>> implements HttpClientResponse {
  _Response(Json data) : super(Stream.value(utf8.encode(jsonEncode(data))));
  @override
  int get statusCode => 200;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() => setBookDay(sampleDay));

  testWidgets('calendar has no location or weather hooks', (t) async {
    final calls = useSettings();
    await boot(t, classic: true);
    await hit(t, by('tab-1'));
    expect(by('weather-open'), findsNothing);
    expect(by('drain'), findsNothing);
    expect(calls, isNot(contains('locationState')));
    expect(Online.values.any((s) => s.name == 'weather'), isFalse);
  });
  testWidgets(
    'F54 a one-time check asks first and ignores a foreign download link in the release payload',
    (t) async {
      final log = useSettings();
      await boot(t, classic: true, referenceSurface: true);
      final dynamic host = t.state(find.byType(Overview));
      host.prefs['releaseRepo'] = 'demo/ledger';
      final fake = _FakeGet(
        (uri) async => {
          'tag_name': 'v9.2.1',
          'html_url': 'https://example.invalid/irrelevant',
        },
      );
      await HttpOverrides.runZoned(() async {
        await hit(t, by('dock-search'));
        await t.enterText(by('global-query'), '版本与来源');
        await animate(t);
        await hit(t, by('action-版本与来源'));
        await hit(t, by('about-check'));
        await hit(t, find.text('取消').last);
        expect(fake.requests, isEmpty);
        await hit(t, by('about-check'));
        await hit(t, find.text('检查').last);
        expect(by('about-release'), findsOneWidget);
        expect(host.prefs['releaseVersion'], 'v9.2.1');
        expect(host.online.enabled(Online.updates), isFalse);
        expect(host.prefs['updatesAuto'], isNot(true));
        expect(
          fake.requests.single.toString(),
          'https://api.github.com/repos/demo/ledger/releases/latest',
        );
      }, createHttpClient: (_) => fake);
      expect(log, isNot(contains('openLink')));
      expect(t.takeException(), isNull);
    },
  );
}
