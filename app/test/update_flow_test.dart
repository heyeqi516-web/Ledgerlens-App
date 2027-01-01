import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart'
    show device, Overview, ledgerLocales, projectRepo;
import 'package:ledger/services.dart';
import 'package:ledger/storage.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'bills_test.dart' show by, hit, pop;

class _Local extends Library {
  _Local() : super(Directory('.')) {
    sample = LedgerBook.showcase();
    personal = LedgerBook.blank();
    preferences.addAll({
      'releaseRepo': projectRepo,
      'updatesAuto': true,
      Online.updates.key: true,
    });
  }
  @override
  Future<bool> save({bool prefsOnly = false}) async => true;
}

void main() {
  late _Local lib;
  late Json prefs;
  late List<String> calls;
  late List<Uri> requests;
  late Future<Json> Function() response;

  Future<void> start(WidgetTester t) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final bus =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    bus.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    bus.setMockMethodCallHandler(device, (c) async {
      if (c.method.startsWith('update') || c.method == 'source') {
        calls.add('${c.method} ${c.arguments}');
        return true;
      }
      return null;
    });
    addTearDown(() {
      t.view.reset();
      bus.setMockMethodCallHandler(SystemChannels.platform, null);
      bus.setMockMethodCallHandler(device, null);
    });
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(393, 854);
    await t.pumpWidget(
      MaterialApp(
        locale: ledgerLocales.first,
        supportedLocales: ledgerLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Overview(
          library: lib,
          classic: true,
          mode: ThemeMode.system,
          restart: () {},
          changeMode: (_) {},
          transport: (uri, headers, data) async {
            requests.add(uri);
            return response();
          },
        ),
      ),
    );
    await t.pump();
  }

  Future<void> resume(WidgetTester t) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
  }

  setUp(() {
    setBookDay(sampleDay);
    lib = _Local();
    prefs = lib.preferences;
    calls = [];
    requests = [];
    response = () async => {'tag_name': 'v9.2.0', 'body': '- 优化更新'};
  });

  testWidgets('refresh is deduplicated and cannot download without a tap', (
    t,
  ) async {
    final reply = Completer<Json>();
    response = () => reply.future;
    await start(t);
    await resume(t);
    expect(requests, hasLength(1));
    reply.complete({'tag_name': 'v9.2.0'});
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(by('update-sheet'), findsOneWidget);
    expect(calls, isEmpty);
    await hit(t, by('update-skip'));
    expect(prefs['releaseSkip'], '$projectRepo#v9.2.0');
    await resume(t);
    expect(by('update-sheet'), findsNothing);
    expect(requests, hasLength(1));
    prefs.remove('success.updates');
    prefs.remove('attempt.updates');
    response = () async => {'tag_name': 'v9.2.1'};
    await resume(t);
    expect(by('update-sheet'), findsOneWidget);
    await hit(t, by('update-later'));
    await resume(t);
    expect(by('update-sheet'), findsNothing);
    (prefs['releaseLater'] as Json)['at'] = DateTime.now()
        .subtract(const Duration(hours: 25))
        .millisecondsSinceEpoch;
    await resume(t);
    expect(by('update-sheet'), findsOneWidget);
    expect(calls, isEmpty);
  });

  testWidgets('a late update never covers a page the user just opened', (
    t,
  ) async {
    final reply = Completer<Json>();
    response = () => reply.future;
    await start(t);
    await hit(t, by('dock-search'));
    reply.complete({'tag_name': 'v9.2.0'});
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(prefs['releaseVersion'], 'v9.2.0');
    expect(by('update-sheet'), findsNothing);
    await pop(t);
    await resume(t);
    expect(by('update-sheet'), findsOneWidget);
  });

  testWidgets('old cached tag works offline without an inferred installer', (
    t,
  ) async {
    prefs['releaseVersion'] = 'v9.2.0';
    response = () async => throw const ServiceFailure('unavailable');
    await start(t);
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(by('update-sheet'), findsOneWidget);
    expect(by('update-download'), findsNothing);
    await hit(t, by('update-github'));
    expect(
      calls.single,
      'source https://github.com/$projectRepo/releases/tag/v9.2.0',
    );
  });

  testWidgets(
    'offline choice suppresses checks, release page remains accessible',
    (t) async {
      prefs[Online.updates.key] = false;
      prefs['releaseVersion'] = 'v9.2.0';
      await start(t);
      await resume(t);
      expect(by('update-sheet'), findsNothing);
      await hit(t, by('dock-search'));
      await t.enterText(by('global-query'), '版本与来源');
      await t.pumpAndSettle();
      await hit(t, by('action-版本与来源'));
      expect(by('about-update'), findsOneWidget);
      await hit(t, by('about-release'));
      expect(requests, isEmpty);
      expect(
        calls.single,
        'source https://github.com/$projectRepo/releases/tag/v9.2.0',
      );
    },
  );
}
