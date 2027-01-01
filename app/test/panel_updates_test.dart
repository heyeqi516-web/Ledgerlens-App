import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show Ledger, Overview, device;
import 'package:ledger/storage.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'classic_entry_test.dart' show reveal, start;
import 'posting_test.dart' show press, tap;

Finder _by(String name) => find.byKey(Key(name));

class _PanelBook extends LedgerBook {
  _PanelBook() : super.blank(demo: true);
  int fullLookups = 0;

  @override
  Entries on(int day) {
    fullLookups++;
    return super.on(day);
  }
}

class _PanelLibrary extends Library {
  _PanelLibrary() : super(Directory('.')) {
    preferences.addAll({'pool': false, 'haptics': false});
    personal = LedgerBook.blank();
    sample = _PanelBook();
    book.add(const Entry(0, '09:00', '早点', 800, Kind.food, account: ''));
    book.add(const Entry(0, '10:00', '车票', 350, Kind.train, account: ''));
    book.add(
      const Entry(
        1,
        '10:00',
        '班车',
        350,
        Kind.train,
        account: '',
        flow: Flow.planned,
        repeat: Repeat.daily,
      ),
    );
  }

  final drafts = <Json?>[];
  bool failNext = false;
  Completer<bool>? nextSave;

  @override
  Future<bool> save({bool prefsOnly = false}) async {
    if (!prefsOnly) drafts.add(book.draft);
    final wait = nextSave;
    nextSave = null;
    if (wait != null) return wait.future;
    final fail = failNext;
    failNext = false;
    return !fail;
  }
}

Future<_PanelLibrary> _open(WidgetTester t, {bool studio = false}) async {
  final lib = _PanelLibrary();
  final channel =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  channel.setMockMethodCallHandler(device, (call) async => null);
  addTearDown(() => channel.setMockMethodCallHandler(device, null));
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(360, 745);
  addTearDown(t.view.reset);
  await t.pumpWidget(Ledger(library: lib, studio: studio));
  await t.pumpAndSettle();
  lib.drafts.clear();
  return lib;
}

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));
  testWidgets(
    'F58 a late write failure leaves undo usable and distinguishes a backup from an unsaved posting',
    (t) async {
      final lib = await _open(t, studio: true);
      final count = lib.book.records.length;
      await tap(t, 2);
      await press(t, '43');
      final delayed = lib.nextSave = Completer<bool>();
      await tap(t, const Key('key-完成'));
      expect(find.textContaining('已记一笔'), findsOneWidget);
      delayed.complete(false);
      await t.pumpAndSettle();
      expect(find.textContaining('已记一笔'), findsNothing);
      expect(find.text('本次更改'), findsOneWidget);
      expect(_by('save-retry').hitTestable(), findsOneWidget);
      expect(lib.book.records.length, count + 1);
      await tap(t, '撤销');
      expect(lib.book.records.length, count);
      expect(_by('save-retry'), findsNothing);
      await tap(t, 2);
      await press(t, '54');
      lib.failedStage = WriteStage.backup;
      lib.failNext = true;
      await tap(t, const Key('key-完成'));
      expect(find.text('账本已存，自动备份失败'), findsOneWidget);
      expect(lib.book.records.length, count + 1);
      await tap(t, const Key('save-retry'));
      expect(lib.book.records.length, count + 1);
      expect(_by('save-retry'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  for (final studio in [true, false]) {
    testWidgets(
      'F58 F60 a failed journal stays visible above the sheet and retries once with no duplicate (G=$studio)',
      (t) async {
        final lib = await _open(t, studio: studio);
        await t.tap(
          studio ? _by('tab-2') : find.byIcon(Icons.add_rounded).first,
        );
        await t.pumpAndSettle();
        expect(_by('key-完成'), findsOneWidget);
        lib.failNext = true;
        await press(t, '17');
        await t.pump(const Duration(milliseconds: 550));
        await t.pumpAndSettle();
        expect(lib.book.draft?['amount'], '17');
        expect(_by('save-retry').hitTestable(), findsOneWidget);
        expect(find.text('账本还没存好，先别退出'), findsOneWidget);
        final pending = lib.nextSave = Completer<bool>();
        await t.tap(_by('save-retry'));
        await t.pump();
        expect(find.text('正在重试'), findsOneWidget);
        await t.tap(_by('save-retry'));
        await t.pump();
        expect(lib.drafts.length, 2);
        pending.complete(true);
        await t.pumpAndSettle();
        expect(_by('save-retry'), findsNothing);
        expect(_by('key-完成').hitTestable(), findsOneWidget);
        final count = lib.book.records.length;
        lib.failNext = true;
        await tap(t, const Key('key-完成'));

        expect(lib.book.records.length, count + 1);
        expect(_by('save-retry').hitTestable(), findsOneWidget);
        expect(find.textContaining('已记一笔'), findsNothing);
        expect(find.text('撤销').hitTestable(), findsOneWidget);
        await tap(t, const Key('save-retry'));
        expect(lib.book.records.length, count + 1);
        expect(
          lib.book.records.values.where((e) => e.fen == 1700),
          hasLength(1),
        );
        expect(_by('save-retry'), findsNothing);
        expect(lib.book.draft, isNull);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'F44 F52 daily receipt, lookup totals and individual hits retain the price at posting',
    (t) async {
      final lib = await _open(t);
      final book = lib.book;
      final dynamic host = t.state(find.byType(Overview));
      host.change(() {
        book.rates['USD'] = const Quote(5000000, '2026-12-01', '初始');
        book.add(const Entry(0, '11:00', '历史票甲', 5000, Kind.food, account: ''));
        book.rates['USD'] = const Quote(10000000, '2026-12-09', '第二次');
        book.add(
          const Entry(0, '11:20', '历史票乙', 8000, Kind.train, account: ''),
        );
        book.rates['USD'] = const Quote(20000000, '2026-12-29', '最新');
        book.base = 'USD';
      });
      await t.pumpAndSettle();
      await tap(t, const Key('deck'));
      // The two earlier CNY rows lack historical USD quotes. Their ¥11.50
      // is estimated at 20, then rounded together with $10 and $8.
      expect(find.textContaining(r'4 笔 · 支出 $18.58'), findsOneWidget);
      expect(find.textContaining('估算'), findsWidgets);
      await tap(t, const Key('day-close'));
      await tap(t, const Key('dock-search'));
      final field = _by('global-query');
      await t.enterText(field, '历史票');
      await t.pumpAndSettle();
      expect(find.textContaining(r'2 笔 · 支出 $18.00'), findsOneWidget);
      expect(find.text(r'−$10.00'), findsOneWidget);
      expect(find.text(r'−$8.00'), findsOneWidget);
      await t.enterText(field, '10.00');
      await t.pumpAndSettle();
      expect(find.text('历史票甲'), findsOneWidget);
      expect(find.text('历史票乙'), findsNothing);
      await t.enterText(field, '班车');
      await t.pumpAndSettle();
      expect(find.text(r'$0.18'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'day sheet reuses a full roll bucket and refreshes after an edit',
    (t) async {
      final lib = await _open(t);
      final book = lib.book as _PanelBook;
      final dynamic host = t.state(find.byType(Overview));
      book.fullLookups = 0;
      await tap(t, const Key('deck'));
      expect(_by('day-sheet'), findsOneWidget);
      expect(find.text('2 笔 · 支出 ¥11.50'), findsOneWidget);
      expect(book.fullLookups, 0);
      host.change(() {
        book.add(const Entry(0, '17:00', '返程', 350, Kind.train, account: ''));
      });
      await t.pumpAndSettle();
      expect(find.text('3 笔 · 支出 ¥15.00'), findsOneWidget);
      expect(find.text('返程'), findsWidgets);
      await tap(t, const Key('day-close'));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'digits, formula and in-place notes leave the category grid and unused keys alone',
    (t) async {
      await start(t, small: true);
      await tap(t, const Key('key-完成'));
      expect(find.textContaining('请输入正数'), findsOneWidget);
      final anchors = ['entry-account', 'key-9', 'cat-food', 'merchant'];
      final initial = {for (final k in anchors) k: t.widget(_by(k))};
      await press(t, '13+5');
      expect(find.text('13 + 5'), findsOneWidget);
      expect(find.textContaining('请输入正数'), findsNothing);
      for (final k in anchors) {
        expect(t.widget(_by(k)), same(initial[k]), reason: k);
      }
      final note = _by('entry-note');
      await t.showKeyboard(note);
      await t.pumpAndSettle();
      t.view.viewInsets = const FakeViewPadding(bottom: 210);
      await t.pumpAndSettle();
      expect(t.getBottomRight(note).dy, lessThanOrEqualTo(650 - 210));
      final grid = t.widget(_by('cat-food'));
      await t.enterText(note, '往返车票');
      await t.pumpAndSettle();
      expect(t.widget(_by('cat-food')), same(grid));
      await t.testTextInput.receiveAction(TextInputAction.done);
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      final dynamic owner = t.state(find.byType(Overview));
      final book = owner.book as LedgerBook;
      await tap(t, const Key('key-完成'));
      final saved = book.records.values.singleWhere((e) => e.note == '往返车票');
      expect(saved.raw, 1800);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'fee panel preserves sibling keys and commits the current expression',
    (t) async {
      await start(t);
      await tap(t, '转账');
      await press(t, '20');
      expect(find.text('转账手续费'), findsNothing);
      expect(find.textContaining('实际到账'), findsNothing);
      await t.longPress(find.byKey(const Key('transfer-direction')));
      await t.pumpAndSettle();
      await tap(t, '转账手续费');
      final other = t.widget(_by('key-9').last);
      for (final k in '2+0.5'.split('')) {
        await t.tap(_by('key-$k').last);
        await t.pump();
      }
      expect(t.widget(_by('key-9').last), same(other));
      await tap(t, '保存');
      expect(find.text('手续费 ¥2.50'), findsOneWidget);
      await tap(t, const Key('key-完成'));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'draft is saved on background before debounce, once per changed value',
    (t) async {
      final lib = await _open(t);
      await t.tap(find.byIcon(Icons.add_rounded).first);
      await t.pumpAndSettle();
      await press(t, '12');
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump(const Duration(milliseconds: 550));
      expect(lib.drafts.map((d) => d?['amount']), ['12']);
      await press(t, '+3');
      await t.pump(const Duration(milliseconds: 550));
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(lib.drafts.map((d) => d?['amount']), ['12', '12+3']);
      expect(find.text('刚填的还没存'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'a long day remains scrollable with large text and hidden amounts',
    (t) async {
      final lib = await _open(t);
      t.platformDispatcher.textScaleFactorTestValue = 1.65;
      addTearDown(t.platformDispatcher.clearAllTestValues);
      final dynamic host = t.state(find.byType(Overview));
      host.change(() {
        host.hidden = true;
        for (var i = 0; i < 44; i++) {
          lib.book.add(
            Entry(
              0,
              '18:${i.toString().padLeft(2, '0')}',
              '收据$i',
              1234,
              Kind.food,
              account: '',
            ),
          );
        }
      });
      await t.pumpAndSettle();
      await tap(t, const Key('deck'));
      Finder inside(Finder match) =>
          find.descendant(of: _by('day-sheet'), matching: match);
      expect(inside(find.textContaining('¥')), findsNothing);
      final bottom = inside(find.text('早点'));
      expect(bottom, findsNothing);
      await t.scrollUntilVisible(
        bottom,
        315,
        scrollable: inside(find.byType(Scrollable)).first,
      );
      await t.pumpAndSettle();
      expect(bottom.hitTestable(), findsOneWidget);
      expect(inside(find.textContaining('¥')), findsNothing);
      await tap(t, const Key('day-close'));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'changing a transfer expression updates the actual recipient amount',
    (t) async {
      await start(t);
      final dynamic owner = t.state(find.byType(Overview));
      final book = owner.book as LedgerBook;
      await tap(t, '转账');
      await press(t, '100');
      await tap(t, const Key('into'));
      await reveal(t, 'choose-account-Plasma 卡');
      expect(find.text('转账手续费'), findsNothing);
      expect(find.textContaining('实际到账'), findsNothing);
      await t.longPress(find.byKey(const Key('transfer-direction')));
      await t.pumpAndSettle();
      await t.tap(find.textContaining('实际到账').last);
      await t.pumpAndSettle();
      for (final c in '18.75'.split('')) {
        await t.tap(_by('key-$c').last);
        await t.pump();
      }
      await tap(t, '保存');
      expect(find.text(r'实际到账 $18.75'), findsOneWidget);
      await press(t, '+1');
      final expected = book.convert(10100, 'CNY', 'USD')!;
      expect(find.text('实际到账 ${cash(expected, 'USD')}'), findsOneWidget);
      final ids = book.records.keys.toSet();
      await tap(t, const Key('key-完成'));
      final saved = book.records.values.singleWhere((e) => !ids.contains(e.id));
      expect((saved.raw, saved.received), (10100, expected));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'resumed draft keeps the latest edit on cancel, then stays deleted across lifecycle and close',
    (t) async {
      final lib = await _open(t);
      final dynamic owner = t.state(find.byType(Overview));
      final count = lib.book.records.length;
      owner.change(() {
        lib.book.draft = {'amount': '938.25', 'title': '本地草稿'};
        owner.hidden = true;
      });
      await t.pumpAndSettle();
      await tap(t, const Key('draft-ticket'));
      final remove = _by('entry-discard');
      expect(t.getCenter(remove).dx, greaterThan(290));
      expect(t.getCenter(remove).dy, lessThan(110));
      expect(find.textContaining('938', findRichText: true), findsNothing);
      await t.enterText(_by('entry-note'), '刚改的备注');
      await t.pump();
      await t.tap(remove);
      await t.pumpAndSettle();
      final snapshot = lib.book.draft!;
      expect(snapshot['note'], '刚改的备注');
      expect(snapshot['amount'], '938.25');
      expect(find.text('丢弃草稿？'), findsOneWidget);
      expect(find.textContaining('938', findRichText: true), findsNothing);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump(const Duration(milliseconds: 700));
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(lib.book.draft, same(snapshot));
      expect(find.text('刚改的备注'), findsOneWidget);
      await tap(t, const Key('entry-discard'));
      final pending = lib.nextSave = Completer<bool>();
      await tap(t, '丢弃');
      expect(lib.book.draft, isNull);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump(const Duration(milliseconds: 700));
      expect(lib.book.draft, isNull);
      pending.complete(true);
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 1));
      expect(_by('merchant'), findsNothing);
      expect(_by('draft-ticket'), findsNothing);
      expect(find.text('接着填'), findsNothing);
      expect(lib.drafts.last, isNull);
      expect(lib.book.draft, isNull);
      expect(lib.book.records.length, count);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'fresh draft stays editable if discarding fails and resets on another entry',
    (t) async {
      final lib = await _open(t);
      await t.tap(find.byIcon(Icons.add_rounded).first);
      await t.pumpAndSettle();
      expect(_by('entry-discard'), findsNothing);
      await press(t, '42');
      await tap(t, const Key('entry-discard'));
      final draft = lib.book.draft;
      expect(draft?['amount'], '42');
      lib.failNext = true;
      await tap(t, '丢弃');
      expect(lib.book.draft, same(draft));
      expect(lib.drafts.last, same(draft));
      expect(_by('entry-discard').hitTestable(), findsOneWidget);
      await tap(t, const Key('key-再记'));
      expect(_by('entry-discard'), findsNothing);
      expect(lib.book.draft, isNull);
      await press(t, '28');
      await tap(t, const Key('entry-discard'));
      await tap(t, '丢弃');
      expect(lib.book.draft, isNull);
      expect(lib.book.records.values.where((e) => e.raw == 4200), hasLength(1));
      expect(lib.book.records.values.where((e) => e.raw == 2800), isEmpty);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'discarding a stale draft does not overwrite its replacement when the editor closes',
    (t) async {
      final lib = await _open(t);
      await t.tap(find.byIcon(Icons.add_rounded).first);
      await t.pumpAndSettle();
      await press(t, '21');
      await tap(t, const Key('entry-discard'));
      final newer = <String, dynamic>{'amount': '34'};
      lib.book.draft = newer;
      await tap(t, '丢弃');
      expect(lib.book.draft, same(newer));
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(lib.book.draft, same(newer));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('closing during a pending write retries only a failed draft', (
    t,
  ) async {
    final lib = await _open(t);
    await t.tap(find.byIcon(Icons.add_rounded).first);
    await t.pumpAndSettle();
    final first = lib.nextSave = Completer<bool>();
    await press(t, '28');
    await t.pump(const Duration(milliseconds: 550));
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(lib.drafts.length, 1);
    first.complete(false);
    await t.pumpAndSettle();
    expect(lib.drafts.map((d) => d?['amount']), ['28', '28']);
    expect(t.takeException(), isNull);
  });

  testWidgets('a failed draft can still retry unchanged on close', (t) async {
    final lib = await _open(t);
    await t.tap(find.byIcon(Icons.add_rounded).first);
    await t.pumpAndSettle();
    lib.failNext = true;
    await press(t, '17');
    await t.pump(const Duration(milliseconds: 550));
    expect(lib.drafts.map((d) => d?['amount']), ['17']);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(lib.drafts.map((d) => d?['amount']), ['17', '17']);
    expect(lib.book.draft?['amount'], '17');
    expect(t.takeException(), isNull);
  });
}
