import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show Overview, device;
import 'package:ledger/storage.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'bills_test.dart' show by, hit, pop;
import 'setup_checklist_test.dart' show checked, mount, onlyPending;

const _confirmed = 'setup.confirmed.widgets';

class _MemoryLibrary extends Library {
  _MemoryLibrary() : super(Directory('.')) {
    demo = false;
    personal = LedgerBook.blank();
    preferences = onlyPending({'widgets'});
  }

  int confirmations = 0;

  @override
  Future<bool> save({bool prefsOnly = false}) async {
    if (prefsOnly && preferences[_confirmed] == true) confirmations++;
    return true;
  }
}

void main() {
  late Json host;
  late int reads;
  late bool accepted;

  setUp(() {
    setBookDay(DateTime.now());
    reads = 0;
    accepted = true;
    host = {'supported': true};
    final channel =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    channel.setMockMethodCallHandler(device, (call) async {
      if (call.method == 'widgetState') {
        reads++;
        return host;
      }
      if (call.method == 'pinWidget') return accepted;
      return null;
    });
    addTearDown(() {
      channel.setMockMethodCallHandler(device, null);
      setBookDay(sampleDay);
    });
  });

  testWidgets(
    'a launcher-installed widget completes setup on first sync only',
    (t) async {
      host = {'supported': false, 'quick': 1};
      final lib = _MemoryLibrary();
      await mount(t, lib.book, lib.preferences, library: lib);
      expect(lib.preferences[_confirmed], isTrue);
      expect(lib.preferences.containsKey('widget.show.personal'), isFalse);
      expect(by('setup-list'), findsNothing);
      final dynamic owner = t.state(find.byType(Overview));
      owner.syncPlatform();
      owner.syncPlatform(afterSave: true);
      await t.pumpAndSettle();
      expect(reads, 1);
      expect(lib.confirmations, 1);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'unsupported counts and rejected or unconfirmed requests stay pending',
    (t) async {
      host.addAll({
        'today': 0,
        'month': -1,
        'budget': true,
        'quick': '1',
        'other': 5,
      });
      final lib = _MemoryLibrary();
      await mount(t, lib.book, lib.preferences, library: lib);
      final dynamic owner = t.state(find.byType(Overview));
      owner.syncPlatform();
      await t.pumpAndSettle();
      expect(reads, 1);
      await hit(t, by('setup-list'));
      await hit(t, by('setup-widgets'));
      accepted = false;
      await hit(t, by('pin-today'));
      expect(lib.preferences[_confirmed], isNull);
      accepted = true;
      await hit(t, by('pin-today'));
      expect(lib.preferences[_confirmed], isNull);
      await t.pump(const Duration(milliseconds: 2100));
      await t.pumpAndSettle();
      expect(lib.preferences[_confirmed], isNull);
      await hit(t, by('pin-today'));
      host['today'] = 1;
      await t.pump(const Duration(milliseconds: 2100));
      await t.pumpAndSettle();
      expect(lib.preferences[_confirmed], isTrue);
      expect(lib.preferences.containsKey('widget.show.personal'), isFalse);
      expect(lib.confirmations, 1);
      await pop(t);
      checked('widgets');
      expect(by('setup-ignore-display'), findsNothing);
      await pop(t);
      expect(by('setup-list'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('a manual addition while away is detected on gallery resume', (
    t,
  ) async {
    final prefs = onlyPending({'widgets'});
    host = {'supported': false};
    await mount(t, LedgerBook.blank(), prefs);
    await hit(t, by('setup-list'));
    await hit(t, by('setup-widgets'));
    expect(prefs[_confirmed], isNull);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    host['budget'] = 1;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(prefs[_confirmed], isTrue);
    expect(reads, 2);
    expect(find.text('已添加 1'), findsOneWidget);
  });

  testWidgets('the sample gallery never completes personal setup', (t) async {
    final prefs = onlyPending({'widgets'});
    host['month'] = 1;
    await mount(t, LedgerBook.showcase(), prefs);
    await hit(t, by('dock-search'));
    await t.enterText(by('global-query'), '桌面组件');
    await t.pumpAndSettle();
    await hit(t, by('action-桌面组件'));
    expect(find.text('已添加 1'), findsOneWidget);
    expect(reads, 1);
    expect(prefs[_confirmed], isNull);
    expect(prefs.containsKey('widget.show.personal'), isFalse);
  });
}
