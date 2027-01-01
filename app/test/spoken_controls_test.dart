import 'package:flutter/semantics.dart' show SemanticsAction, SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show Overview;
import 'package:material_ui/material_ui.dart' hide Flow;

import 'classic_entry_test.dart' show start;
import 'overview_test.dart' show boot;
import 'posting_test.dart' show press, tap;

Finder _by(String id) => find.byKey(Key(id));

SemanticsNode _spoken(Pattern label, {bool button = false}) {
  final matches = find.semantics.byLabel(label).evaluate();
  expect(matches, hasLength(1), reason: '$label');
  final node = matches.single;
  if (button) {
    expect(node.flagsCollection.isButton, isTrue, reason: '$label');
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
  }
  return node;
}

Future<void> _readTap(WidgetTester t, Pattern label) async {
  _spoken(label, button: true);
  t.semantics.tap(find.semantics.byLabel(label));
  await t.pumpAndSettle();
}

Future<void> _home(WidgetTester t, {bool hide = false}) async {
  await boot(t, classic: true, size: const Size(360, 745));
  if (hide) {
    await t.tap(find.byIcon(Icons.visibility_outlined).first);
    await t.pumpAndSettle();
  }
}

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));

  testWidgets(
    'spoken calculator exposes actionable operators, account and date controls',
    (t) async {
      await start(t);
      _spoken(RegExp('^账户，支付宝'), button: true);
      final date = _spoken(RegExp('^日期，今天'), button: true);
      expect(date.hint, contains('长按'));
      expect(
        date.getSemanticsData().hasAction(SemanticsAction.longPress),
        isTrue,
      );
      expect(
        find.semantics.byLabel(RegExp(r'^(account|date|note)\b')).evaluate(),
        isEmpty,
      );
      await press(t, '5');
      await _readTap(t, '加');
      await press(t, '2');
      await _readTap(t, '小数点');
      await press(t, '5');
      await _readTap(t, '减');
      await press(t, '1');
      expect(find.text('5 + 2.5 − 1'), findsOneWidget);
      final key = _spoken('退格', button: true);
      expect(key.hint, contains('长按清空'));
      t.semantics.longPress(find.semantics.byLabel('退格'));
      await t.pumpAndSettle();
      expect(find.text('5 + 2.5 − 1'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'the note opens inline, keeps its extended editor and resets on consecutive entries',
    (t) async {
      await start(t, small: true);
      final dynamic owner = t.state(find.byType(Overview));
      final book = owner.book as LedgerBook;
      final before = book.records.keys.toSet();
      final note = _by('entry-note');
      final keypad = _by('key-再记');
      final rect = t.getRect(keypad);
      await press(t, '9.9');
      await t.tap(note);
      await t.enterText(note, '旅程');
      await t.pumpAndSettle();
      expect(find.byType(TextFormField), findsOneWidget);
      expect(find.text('日期与周期'), findsNothing);
      expect(t.getRect(keypad), rect);
      await _readTap(t, '展开备注');
      expect(find.text('日期与周期'), findsNothing);
      await t.enterText(find.byType(TextFormField).last, '旅程补记');
      await tap(t, '完成');
      expect(find.text('旅程补记'), findsOneWidget);
      await tap(t, const Key('entry-date'));
      expect(find.text('日期与周期'), findsOneWidget);
      await _readTap(t, RegExp('^周期与计划，'));
      expect(find.text('记为计划'), findsOneWidget);
      await tap(t, const Key('date-confirm'));
      expect(find.text('旅程补记'), findsOneWidget);
      await tap(t, const Key('key-再记'));
      final entry = book.records.values.singleWhere(
        (e) => !before.contains(e.id),
      );
      expect(entry.note, '旅程补记');
      expect(find.text('旅程补记'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'inline draft stays above the soft keyboard and survives leaving and resuming',
    (t) async {
      await start(t, small: true);
      final dynamic owner = t.state(find.byType(Overview));
      final book = owner.book as LedgerBook;
      final note = _by('entry-note');
      await press(t, '13');
      await t.showKeyboard(note);
      t.view.viewInsets = const FakeViewPadding(bottom: 312);
      await t.enterText(note, '待保存备注');
      await t.pumpAndSettle();
      expect(t.getBottomRight(note).dy, lessThanOrEqualTo(650 - 312));
      expect(t.testTextInput.isVisible, isTrue);
      await t.testTextInput.receiveAction(TextInputAction.done);
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(book.draft?['note'], '待保存备注');
      await tap(t, '接着填');
      expect(find.text('待保存备注'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'focused note retains a field label at large scale and low height',
    (t) async {
      await boot(
        t,
        classic: true,
        size: const Size(320, 532),
        scale: 2,
        night: true,
      );
      await t.tap(find.byIcon(Icons.add_rounded).first);
      await t.pumpAndSettle();
      final note = _by('entry-note');
      await t.ensureVisible(note);
      await t.pumpAndSettle();
      final hint = find.descendant(of: note, matching: find.text('备注'));
      expect(
        t.getCenter(hint).dy,
        closeTo(t.getCenter(_by('entry-date')).dy, 2),
      );
      expect(t.getSize(note).height, greaterThanOrEqualTo(48));
      final empty = t.getSemantics(note);
      expect(empty.flagsCollection.isTextField, isTrue);
      expect((empty.label + empty.hint).trim(), '备注');
      await t.tap(note);
      t.view.viewInsets = const FakeViewPadding(bottom: 255);
      await t.enterText(note, '地铁与公交换乘');
      await t.pumpAndSettle();
      expect(t.getBottomRight(note).dy, lessThanOrEqualTo(532 - 255));
      expect(t.getSize(note).width, greaterThan(170));
      expect(_by('entry-account'), findsNothing);
      final input = t.getSemantics(note);
      expect(input.flagsCollection.isTextField, isTrue);
      expect(input.label, '备注');
      expect(input.value, '地铁与公交换乘');
      await t.tap(_by('entry-note-collapse'));
      await t.pumpAndSettle();
      expect(_by('entry-account'), findsOneWidget);
      expect(_by('entry-date'), findsOneWidget);
      expect(find.text('地铁与公交换乘'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  for (final hidden in [false, true]) {
    testWidgets(
      'daily drawer reads both currencies or hides both, with independent close ($hidden)',
      (t) async {
        await _home(t, hide: hidden);
        await tap(t, const Key('deck'));
        final row = _spoken(RegExp('^Copilot Pro，'), button: true);
        expect(row.label, contains('周期账单'));
        if (hidden) {
          expect(row.label, contains('金额已隐藏'));
          expect(row.label, isNot(matches(RegExp(r'.*(66\.75|10\.00|[¥$])'))));
        } else {
          expect(row.label, contains('¥66.75'));
          expect(row.label, contains(r'$10.00'));
        }
        await _readTap(t, '关闭');
        expect(_by('day-sheet'), findsNothing);
        expect(_by('deck'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'a spoken tap can open a receipt after the app resumes without a pointer',
    (t) async {
      await _home(t);
      await tap(t, const Key('deck'));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      await _readTap(t, RegExp('^地铁，'));
      expect(find.text('再记一笔'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  for (final (increase, hidden) in [
    (false, false),
    (true, false),
    (false, true),
  ]) {
    testWidgets(
      'report reads total before a signed comparison ($increase, $hidden)',
      (t) async {
        await _home(t, hide: hidden);
        if (increase) {
          final dynamic owner = t.state(find.byType(Overview));
          final book = owner.book as LedgerBook;
          owner.change(
            () => book.add(
              Entry(0, '14:25', '测试', 100000, Kind.food, account: '支付宝'),
            ),
          );
          await t.pumpAndSettle();
        }
        await tap(t, 3);
        final headline = _spoken(RegExp('^12月支出，'));
        if (hidden) {
          expect(headline.label, '12月支出，金额已隐藏');
          expect(_by('classic-compare'), findsNothing);
        } else {
          expect(
            headline.label,
            increase
                ? '12月支出，¥14,089.26，比上月同期多 ¥876.22'
                : '12月支出，¥13,089.26，比上月同期少 ¥123.78',
          );
        }
      },
    );
  }

  testWidgets(
    'search commands and selected results are actionable named buttons',
    (t) async {
      await _home(t);
      await tap(t, const Key('dock-search'));
      for (final label in [
        '记一笔支出',
        '记一笔收入',
        '账户之间转账',
        '添加周期账单',
        '记一笔欠款或借出',
        '添加账户',
        '游戏充值',
      ]) {
        _spoken(label, button: true);
      }
      await t.enterText(_by('global-query'), 'Plasma');
      await t.pumpAndSettle();
      final card = RegExp('^Plasma 卡\\n');
      await _readTap(t, card);
      final dynamic selected = t.state(find.byType(Overview));
      expect(selected.account, 'Plasma 卡');
      expect(find.text('调余额'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
