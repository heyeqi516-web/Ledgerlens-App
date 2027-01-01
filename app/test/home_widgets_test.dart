import 'dart:convert';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/main.dart';
import 'package:ledger/book.dart';
import 'package:ledger/period.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));

  test(
    'desktop totals use posted income and expenses only, without merchant data',
    () {
      final sample = SampleBook();
      sample.add(
        const Entry(
          0,
          '12:30',
          '不显示商户',
          10000,
          Kind.market,
          flow: Flow.transfer,
          to: '银行卡',
          note: '不显示备注',
        ),
      );
      final digest = desktopDigest(
        sample,
        SpendingIndex(sample.all),
        {},
        hidden: false,
      );
      expect(digest['days']['2026-12-29'], {
        'paid': '¥66.50',
        'income': '¥0.00',
      });
      final m = digest['months']['2026-12'];
      expect(m['paid'], '¥5,383.50');
      expect(m['income'], '¥12,800.00');
      expect(m['remaining'], '¥2,616.50');
      expect(m['balance'], '¥7,416.50');
      expect(m['percent'], 67);
      final text = jsonEncode(digest);
      for (final key in ['商户', '备注', '独立咖啡馆', '银行卡', '音乐会员', '微信钱包']) {
        expect(text, isNot(contains(key)));
      }
    },
  );

  test(
    'budget tile follows focus, skips excluded expenses and respects privacy',
    () {
      final book = LedgerBook.blank()
        ..weekBudget = 10000
        ..budget = 50000;
      book.add(const Entry(0, '10:00', '午餐', 2500, Kind.food, account: ''));
      book.add(
        const Entry(
          0,
          '11:00',
          '代垫',
          9000,
          Kind.food,
          account: '',
          excludeBudget: true,
        ),
      );
      final index = SpendingIndex(book.all);
      Json digest(String focus) => desktopDigest(book, index, {
        'budget.focus': focus,
        'language': 'en',
      }, hidden: false);
      Json budget(Json data) =>
          data['budgets'][data['budgetDates']['2026-12-29']];
      final weekly = digest('week');
      expect(weekly['weekly'], true);
      expect(weekly['english'], true);
      expect(weekly['days']['2026-12-29']['paid'], '¥115.00');
      expect(budget(weekly)['remaining'], '¥75.00');
      expect(budget(weekly)['limit'], '¥100.00');
      expect(budget(digest('month'))['limit'], '¥500.00');
      expect(budget(weekly)['percent'], 25);
      expect(budget(digest('month'))['remaining'], '¥475.00');
      final locked = desktopDigest(book, index, {
        'budget.focus': 'week',
      }, hidden: true);
      expect(locked['weekly'], isTrue);
      expect(locked.containsKey('budgets'), isFalse);
      expect(
        desktopDigest(book, index, {}, hidden: true).containsKey('budgets'),
        false,
      );
    },
  );

  test(
    'F52 F57 home screen amounts match the statement after a quote refresh',
    () {
      final book = LedgerBook.showcase()..base = 'USD';
      final index = SpendingIndex(book.all);
      Json snapshot() => desktopDigest(book, index, {}, hidden: false);
      final original = snapshot();
      expect(original['days']['2026-12-29']['paid'], r'$11.81');
      final monthly = original['months']['2026-12'];
      expect(monthly['paid'], r'$1,960.94');
      expect(monthly['income'], r'$3,553.15');
      expect(monthly['balance'], r'$1,592.22');
      expect(monthly['remaining'], r'$167.65');
      expect(monthly['over'], isTrue);
      book.rates['USD'] = const Quote(8000000, '2026-12-29', 'manual');
      book.touch();
      final updated = snapshot();
      expect(updated['days'], original['days']);
      expect(updated['months']['2026-12']['paid'], monthly['paid']);
      expect(updated['months']['2026-12']['remaining'], r'$460.94');
      book.budget = 1;
      book.touch();
      expect(snapshot()['months']['2026-12'].containsKey('percent'), isFalse);
      final tiny = snapshot();
      expect(tiny['budgets'][tiny['budgetDates']['2026-12-29']], {
        'unavailable': true,
      });
      final hidden = desktopDigest(book, index, {}, hidden: true);
      expect(hidden.containsKey('months'), isFalse);
      expect(hidden.containsKey('days'), isFalse);
    },
  );

  test(
    'personal book shows amounts unless disabled explicitly or masked globally',
    () {
      final personal = LedgerBook.blank();
      personal.add(const Entry(0, '13:52', '午餐', 3090, Kind.food, account: ''));
      final index = SpendingIndex(personal.all);
      Json digest(Json p, {bool hidden = false}) =>
          desktopDigest(personal, index, p, hidden: hidden);
      final expected = {
        'date': '2026-12-29',
        'demo': false,
        'theme': 'system',
        'masked': true,
      };
      expect(digest({})['masked'], false);
      expect(digest({'widget.show.sample': false})['masked'], false);
      expect(digest({'widget.show.personal': false}), expected);
      expect(digest({'widget.show.personal': true}, hidden: true), expected);
      expect(
        digest({'widget.show.personal': true})['days']['2026-12-29']['paid'],
        '¥30.90',
      );
      final sample = SampleBook();
      final locked = desktopDigest(sample, SpendingIndex(sample.all), {
        'widget.show.sample': false,
        'theme': 'dark',
      }, hidden: false);
      expect(locked, {
        'date': '2026-12-29',
        'demo': true,
        'theme': 'dark',
        'masked': true,
      });
    },
  );

  test(
    'desktop rows follow civil dates across New Year with exact base currency',
    () {
      setBookDay(DateTime(2026, 12, 31));
      final personal = LedgerBook.blank()
        ..base = 'USD'
        ..budget = 6000;
      personal.rates['USD'] = const Quote(7500000, '2026-12-31', 'manual');
      personal.add(const Entry(0, '08:01', '早餐', 750, Kind.food, account: ''));
      personal.add(
        const Entry(
          1,
          '08:02',
          '新年',
          15000,
          Kind.pay,
          flow: Flow.income,
          account: '',
        ),
      );
      personal.add(const Entry(2, '10:07', '房租', 7500, Kind.home, account: ''));
      personal.add(
        const Entry(
          2,
          '12:18',
          '待付',
          999,
          Kind.music,
          flow: Flow.planned,
          account: '',
        ),
      );
      final digest = desktopDigest(personal, SpendingIndex(personal.all), {
        'widget.show.personal': true,
      }, hidden: false);
      expect(digest['days']['2026-12-31']['paid'], r'$1.00');
      expect(digest['days']['2027-01-01']['income'], r'$20.00');
      expect(digest['days']['2027-01-02']['paid'], r'$10.00');
      final jan = digest['months']['2027-01'];
      expect(jan['percent'], 125);
      expect(jan['over'], isTrue);
      expect(jan['remaining'], r'$2.00');
      expect(jan['balance'], r'$10.00');
      expect(digest['zero'], r'$0.00');
    },
  );

  testWidgets('launcher capability, masked digest and declined pin fallback', (
    t,
  ) async {
    final platform =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final changes = <Json>[];
    final pins = <String>[];
    var monthCount = 0;
    platform.setMockMethodCallHandler(device, (call) async {
      switch (call.method) {
        case 'syncWidgets':
          changes.add(jsonDecode(call.arguments as String) as Json);
          return null;
        case 'widgetState':
          return {'supported': true, 'today': 1, 'month': monthCount};
        case 'pinWidget':
          pins.add(call.arguments as String);
          return call.arguments == 'month';
        default:
          return null;
      }
    });
    addTearDown(() => platform.setMockMethodCallHandler(device, null));
    await boot(t, size: const Size(320, 680), night: true, scale: 1.25);
    Future<void> tap(Finder target) async {
      await t.ensureVisible(target);
      await t.pumpAndSettle();
      await t.tap(target);
      await t.pumpAndSettle();
    }

    await tap(find.byIcon(Icons.tune_rounded));
    await tap(find.text('桌面组件'));
    expect(find.text('今日小票'), findsOneWidget);
    expect(find.text('本月收支'), findsOneWidget);
    expect(changes.last['masked'], isFalse);
    await tap(find.byKey(const Key('desktop-amounts')));
    expect(changes.last['masked'], isTrue);
    expect(changes.last.containsKey('days'), isFalse);
    await tap(find.byKey(const Key('pin-today')));
    expect(find.textContaining('长按桌面'), findsOneWidget);
    await tap(find.byKey(const Key('pin-budget')));
    await tap(find.byKey(const Key('pin-quick')));
    await tap(find.byKey(const Key('pin-month')));
    expect(pins, ['today', 'budget', 'quick', 'month']);
    expect(find.text('请在桌面确认添加'), findsOneWidget);
    // A launcher can acknowledge the API request yet never show its dialog.
    await t.pump(const Duration(milliseconds: 2100));
    await t.pumpAndSettle();
    final manual = find.textContaining('长按桌面');
    expect(manual, findsOneWidget);
    expect(t.getTopLeft(manual).dy, greaterThanOrEqualTo(0));
    expect(t.getBottomRight(manual).dy, lessThan(680));
    expect(
      t.getTopLeft(manual).dy,
      greaterThan(t.getCenter(find.byKey(const Key('pin-month'))).dy),
    );
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    monthCount = 1;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text('请在桌面确认添加'), findsNothing);
    expect(manual, findsNothing);
    expect(find.text('已添加 1'), findsWidgets);
    expect(t.takeException(), isNull);
  });

  testWidgets('a confirmed pin updates in place without a resume', (t) async {
    final platform =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var count = 0;
    final previews = <String>[];
    platform.setMockMethodCallHandler(device, (call) async {
      switch (call.method) {
        case 'widgetState':
          return {'supported': true, 'budget': count};
        case 'widgetPreview':
          final name = (call.arguments as Map)['kind'] as String;
          previews.add(name);
          if (name == 'month') throw PlatformException(code: 'unsupported');
          return null;
        case 'pinWidget':
          count++;
          return true;
        default:
          return null;
      }
    });
    addTearDown(() => platform.setMockMethodCallHandler(device, null));
    await boot(t, size: const Size(320, 640), scale: 1.8);
    final dynamic owner = t.state(find.byType(Overview));
    owner.change(() => owner.reduced = true);
    await t.pumpAndSettle();
    for (final target in [
      find.byIcon(Icons.tune_rounded),
      find.text('桌面组件'),
      find.byKey(const Key('pin-budget')),
    ]) {
      await t.ensureVisible(target);
      await t.pumpAndSettle();
      await t.tap(target);
      await t.pumpAndSettle();
    }
    expect(previews, containsAllInOrder(['today', 'month', 'budget', 'quick']));
    expect(find.text('请在桌面确认添加'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 2100));
    await t.pumpAndSettle();
    expect(find.textContaining('长按桌面'), findsNothing);
    expect(find.text('已添加 1'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'unsupported launchers show the manual route, not a dead pin button',
    (t) async {
      final platform =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final snapshots = <Json>[];
      var appearance = '420/1/day';
      platform.setMockMethodCallHandler(device, (call) async {
        if (call.method == 'widgetState') {
          return {'supported': false, 'appearance': appearance};
        }
        if (call.method == 'widgetPreview') {
          final args = call.arguments as Map;
          snapshots.add(jsonDecode(args['snapshot'] as String) as Json);
          return base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
          );
        }
        return null;
      });
      addTearDown(() => platform.setMockMethodCallHandler(device, null));
      await boot(t);
      await t.tap(find.byIcon(Icons.tune_rounded));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('桌面组件'));
      await t.tap(find.text('桌面组件'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('pin-today')), findsNothing);
      expect(find.text('长按桌面空白处 → 小组件 → Ledger'), findsOneWidget);
      final dynamic owner = t.state(find.byType(Overview, skipOffstage: false));
      expect(snapshots.last['masked'], isFalse);
      expect(snapshots, hasLength(4));
      Future<void> resume() async {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pumpAndSettle();
      }

      await resume();
      expect(snapshots, hasLength(4));
      appearance = '420/1/night';
      await resume();
      expect(snapshots, hasLength(8));
      owner.change(() => owner.hidden = true);
      await t.pumpAndSettle();
      expect(snapshots, hasLength(12));
      expect(snapshots.last['masked'], isTrue);
      expect(snapshots.last.containsKey('days'), isFalse);
      expect(snapshots.last.containsKey('budgets'), isFalse);
      expect(t.takeException(), isNull);
    },
  );
}
