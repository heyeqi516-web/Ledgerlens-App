import 'dart:async';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show device, Ledger, Overview;
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;

void main() {
  final add = find.byKey(const Key('tab-2'));
  final strip = find.byKey(const Key('hold-voice'));
  Iterable<String?> panelText(WidgetTester t) => t
      .widgetList<Text>(find.descendant(of: strip, matching: find.byType(Text)))
      .map((w) => w.data);
  final done = find.byKey(const Key('key-完成'));
  final mic = find.byKey(const Key('entry-voice'));
  final calls = <String>[];
  late Completer<String?> reply;
  late LedgerBook book;
  late int before;
  late dynamic owner;

  Future<void> start(WidgetTester t, {bool permission = false}) async {
    calls.clear();
    reply = Completer<String?>();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(device, (call) async {
      if ({
        'holdDictation',
        'dictate',
        'finishDictation',
        'cancelDictation',
      }.contains(call.method)) {
        calls.add(call.method);
      }
      if (call.method == 'holdDictation') {
        if (permission) throw PlatformException(code: 'permission');
        return reply.future;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(device, null));
    await boot(t, classic: true, size: const Size(360, 740));
    owner = t.state(find.byType(Overview));
    book = owner.book;
    before = book.records.length;
  }

  Future<TestGesture> hold(WidgetTester t, Finder f) async {
    final g = await t.startGesture(t.getCenter(f));
    await t.pump(const Duration(milliseconds: 390));
    await t.pump();
    return g;
  }

  testWidgets(
    'holding the plus captures in place; releasing stops and only fills a draft',
    (t) async {
      await start(t);
      final g = await hold(t, add);
      expect(calls, ['holdDictation']);
      expect(strip, findsOneWidget);
      expect(find.text('说好了'), findsNothing);
      expect(find.text('键盘输入'), findsNothing);
      expect(done, findsNothing);
      owner.speechProgress.value = '昨天打车';
      owner.heldVoice.level(.56);
      await t.pump();
      expect(find.text('昨天打车'), findsOneWidget);
      await g.up();
      await t.pump();
      expect(calls, ['holdDictation', 'finishDictation']);
      expect(panelText(t), ['识别中', '昨天打车']);
      expect(done, findsNothing);
      reply.complete('昨天打车三十六块');
      await t.pumpAndSettle();
      expect(strip, findsNothing);
      expect(done, findsOneWidget);
      expect(book.records, hasLength(before));
      await t.tap(done);
      await t.pumpAndSettle();
      expect(book.records, hasLength(before + 1));
      expect(book.records.values.last.raw, 3600);
      expect(book.records.values.last.day, -1);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'live levels animate only the centered panel and settle on silence',
    (t) async {
      await start(t);
      final g = await hold(t, add);
      await t.pump(const Duration(milliseconds: 210));
      final wave = find.byKey(const Key('hold-wave'));
      final dynamic painter = t.widget<CustomPaint>(wave).painter;
      expect(t.getCenter(strip).dx, closeTo(t.view.physicalSize.width / 2, 1));
      expect(
        t.getCenter(strip).dy,
        closeTo(t.view.physicalSize.height / 2, 15),
      );
      expect(painter.heightAt(0), 4.0);
      owner.heldVoice.level(.006);
      await t.pump(const Duration(milliseconds: 80));
      expect(painter.heightAt(0), 4.0);
      owner.heldVoice.level(.45);
      await t.pump();
      await t.pump(const Duration(milliseconds: 26));
      final early = painter.heightAt(0) as double;
      expect(early, greaterThan(12));
      expect(early, greaterThan(painter.heightAt(9)));
      await t.pump(const Duration(milliseconds: 54));
      expect(painter.heightAt(0), greaterThan(early));
      owner.speechProgress.value = '昨天花了十二';
      await t.pump();
      await t.pump(const Duration(milliseconds: 48));
      expect(find.text('昨天花了十二'), findsOneWidget);
      await t.pump(const Duration(milliseconds: 200));
      await t.pump(const Duration(milliseconds: 205));
      expect(painter.heightAt(0), 4.0);
      owner.heldVoice.level(.9);
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(painter.heightAt(0), greaterThan(40));
      await g.up();
      await t.pump();
      expect(painter.heightAt(0), 4.0);
      reply.complete('');
      await t.pumpAndSettle();
      expect(strip, findsNothing);
      expect(book.records, hasLength(before));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'first audio frame signals readiness once, even before any words',
    (t) async {
      await start(t);
      final g = await hold(t, add);
      await t.pump(const Duration(milliseconds: 180));
      expect(owner.speechProgress.value, isNull);
      expect(panelText(t), ['识别中', '上滑取消']);
      owner.heldVoice.level(0.0);
      await t.pump();
      expect(owner.speechProgress.value, isEmpty);
      expect(panelText(t), ['识别中', '上滑取消']);
      owner.heldVoice.level(.57);
      await t.pump();
      await t.pump(const Duration(milliseconds: 230));
      expect(panelText(t), ['识别中', '上滑取消']);
      owner.speechProgress.value = '早餐';
      owner.heldVoice.level(.74);
      await t.pump();
      expect(
        find.descendant(of: strip, matching: find.text('早餐')),
        findsOneWidget,
      );
      await g.cancel();
      await t.pumpAndSettle();
      expect(strip, findsNothing);
      expect(book.records, hasLength(before));
    },
  );

  testWidgets(
    'partial updates do not dim earlier words, follow the tail and vanish on cancel',
    (t) async {
      await start(t);
      final g = await hold(t, add);
      final words = find.byKey(const Key('hold-words'));
      double opacity() => t.widget<Opacity>(words).opacity;
      owner.speechProgress.value = '晚';
      await t.pump();
      expect(opacity(), lessThan(1));
      await t.pump(const Duration(milliseconds: 55));
      final entering = opacity();
      owner.speechProgress.value = '晚餐';
      await t.pump();
      expect(opacity(), greaterThanOrEqualTo(entering));
      await t.pump(const Duration(milliseconds: 90));
      expect(opacity(), 1);
      final viewport = find.byKey(const Key('hold-transcript'));
      final sentence = '昨天和朋友们去家附近吃了晚饭，用手机支付了' * 6;
      for (final text in ['$sentence五十元', '$sentence不对是四十五元']) {
        owner.speechProgress.value = text;
        await t.pump();
        expect(opacity(), 1);
        final box = t.getRect(viewport);
        final textBox = t.getRect(find.text(text));
        expect(textBox.height, greaterThan(box.height));
        expect(textBox.bottom, closeTo(box.bottom, .5));
      }
      await g.moveBy(const Offset(0, -90));
      await t.pump();
      expect(words, findsNothing);
      expect(find.textContaining('四十五元'), findsNothing);
      expect(find.text('松开取消'), findsOneWidget);
      await g.up();
      reply.complete('晚到的结果四十五元');
      await t.pumpAndSettle();
      expect(strip, findsNothing);
      expect(book.records, hasLength(before));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'only the vertical hint is visible, including dark large text and hidden amounts',
    (t) async {
      await start(t);
      final dynamic app = t.state(find.byType(Ledger));
      app.chooseLocale('en');
      t.view.physicalSize = const Size(320, 640);
      t.platformDispatcher.textScaleFactorTestValue = 1.7;
      t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await t.pumpAndSettle();
      Finder inside(Finder finder) =>
          find.descendant(of: strip, matching: finder);
      for (final hidden in [false, true]) {
        owner.change(() => owner.hidden = hidden);
        await t.pumpAndSettle();
        reply = Completer<String?>();
        final g = await hold(t, add);
        owner.speechProgress.value = '早餐八块五';
        await t.pump(const Duration(milliseconds: 200));
        expect(
          inside(find.text('早餐八块五')),
          hidden ? findsNothing : findsOneWidget,
        );
        expect(inside(find.byType(Icon)), findsNothing);
        expect(panelText(t), [
          'Transcribing',
          if (!hidden) '早餐八块五',
          'Slide up to cancel',
        ]);
        await g.moveBy(const Offset(88, -72));
        await t.pumpAndSettle();
        expect(panelText(t), ['Release to cancel']);
        expect(inside(find.text('早餐八块五')), findsNothing);
        await g.cancel();
        reply.complete(null);
        await t.pumpAndSettle();
      }
      expect(book.records, hasLength(before));
      expect(t.takeException(), isNull);
    },
  );

  for (final dx in [-95.0, 95.0]) {
    testWidgets(
      'horizontal release (dx=$dx) keeps the editable draft, never posts',
      (t) async {
        await start(t);
        final g = await hold(t, add);
        owner.speechProgress.value = '昨天午饭';
        await g.moveBy(Offset(dx, -16));
        await t.pump(const Duration(milliseconds: 90));
        expect(find.text('识别中'), findsOneWidget);
        expect(find.text('昨天午饭'), findsOneWidget);
        expect(find.text('上滑取消'), findsOneWidget);
        expect(calls, ['holdDictation']);
        await g.up();
        await t.pump();
        expect(calls, ['holdDictation', 'finishDictation']);
        reply.complete('昨天午饭二十元');
        await t.pumpAndSettle();
        final review = find.byKey(const Key('voice-review-text'));
        expect(review, findsNothing);
        expect(done, findsOneWidget);
        expect(owner.tab, 0);
        expect(book.records, hasLength(before));
        await t.tap(find.text('改文字'));
        await t.pumpAndSettle();
        expect(review, findsOneWidget);
        await t.enterText(review, '昨天午饭十二元');
        await t.tap(find.text('填入草稿'));
        await t.pumpAndSettle();
        expect(done, findsOneWidget);
        expect(book.records, hasLength(before));
        await t.tap(done);
        await t.pumpAndSettle();
        expect(book.records.values.last.raw, 1200);
        expect(book.records, hasLength(before + 1));
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'cancel follows vertical distance only, with a stable boundary and one capture',
    (t) async {
      await start(t);
      final g = await hold(t, add);
      owner.speechProgress.value = '地铁';
      final origin = t.getCenter(add);
      Future<void> check(Offset offset, bool cancelling) async {
        await g.moveTo(origin + offset);
        await t.pump();
        expect(panelText(t), cancelling ? ['松开取消'] : ['识别中', '地铁', '上滑取消']);
        expect(
          find.descendant(of: strip, matching: find.text('地铁')),
          cancelling ? findsNothing : findsOneWidget,
        );
        expect(calls, ['holdDictation']);
      }

      await check(const Offset(-94, -63), false);
      await check(const Offset(-94, -66), true);
      await check(const Offset(97, -52), true);
      await check(const Offset(106, -44), false);
      await check(const Offset(-80, -56), false);
      await g.up();
      reply.complete('地铁');
      await t.pumpAndSettle();
      expect(calls, ['holdDictation', 'finishDictation']);
      expect(done, findsOneWidget);
      expect(book.records, hasLength(before));
      await t.tap(done);
      await t.pumpAndSettle();
      expect(book.records, hasLength(before));
      expect(done, findsOneWidget);
      await t.tap(find.byKey(const Key('key-4')));
      await t.pumpAndSettle();
      expect(book.records, hasLength(before));
      await t.tap(done);
      await t.pumpAndSettle();
      expect(book.records, hasLength(before + 1));
      expect(book.records.values.last.raw, 400);
    },
  );

  testWidgets('privacy changes end capture and redact partial words', (
    t,
  ) async {
    await start(t);
    final g = await hold(t, add);
    owner.speechProgress.value = '隐藏之前九十九元';
    await t.pump();
    expect(find.text('隐藏之前九十九元'), findsOneWidget);
    owner.change(() => owner.hidden = true);
    await t.pump();
    expect(find.text('隐藏之前九十九元'), findsNothing);
    await g.up();
    reply.complete('晚到五十元');
    await t.pumpAndSettle();
    expect(calls, ['holdDictation', 'cancelDictation']);
    expect(strip, findsNothing);
    expect(done, findsNothing);
    expect(book.records, hasLength(before));
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'explicit draft correction never discloses text after hiding amounts',
    (t) async {
      await start(t);
      final g = await hold(t, add);
      await g.up();
      reply.complete('机密金额五百元');
      await t.pumpAndSettle();
      await t.tap(find.text('改文字'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('voice-review-text')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('voice-review-text')),
          matching: find.text('机密金额五百元'),
        ),
        findsOneWidget,
      );
      owner.change(() => owner.hidden = true);
      await t.pump();
      expect(find.text('机密金额五百元'), findsNothing);
      expect(find.text('填入草稿'), findsNothing);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(book.records, hasLength(before));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'slide up cancels and discards late recognition without posting',
    (t) async {
      await start(t);
      final g = await hold(t, add);
      await g.moveBy(const Offset(0, -92));
      await t.pumpAndSettle();
      expect(find.text('松开取消'), findsOneWidget);
      await g.up();
      reply.complete('昨天打车三十六块');
      await t.pumpAndSettle();
      expect(calls, ['holdDictation', 'cancelDictation']);
      expect(strip, findsNothing);
      expect(done, findsNothing);
      expect(book.records, hasLength(before));
    },
  );

  testWidgets(
    'a partial slide back recovers; early recognizer result waits for release',
    (t) async {
      await start(t);
      final g = await hold(t, add);
      await g.moveBy(const Offset(0, -90));
      await t.pump();
      reply.complete('买菜二十五块');
      await t.pumpAndSettle();
      expect(done, findsNothing);
      await g.moveBy(const Offset(0, 80));
      await t.pumpAndSettle();
      expect(find.text('松开取消'), findsNothing);
      await g.up();
      await t.pumpAndSettle();
      expect(done, findsOneWidget);
      expect(book.records, hasLength(before));
      expect(calls, ['holdDictation']);
    },
  );

  testWidgets('pointer cancel and backgrounding do not resurrect a draft', (
    t,
  ) async {
    await start(t);
    final first = await hold(t, add);
    await first.cancel();
    await t.pumpAndSettle();
    expect(strip, findsNothing);
    final prior = reply;
    reply = Completer<String?>();
    final second = await hold(t, add);
    prior.complete('地铁三元');
    await t.pump();
    expect(strip, findsOneWidget);
    owner.didChangeAppLifecycleState(AppLifecycleState.inactive);
    await second.up();
    reply.complete('晚餐四十元');
    await t.pumpAndSettle();
    expect(calls, [
      'holdDictation',
      'cancelDictation',
      'holdDictation',
      'cancelDictation',
    ]);
    expect(strip, findsNothing);
    expect(done, findsNothing);
    expect(book.records, hasLength(before));
  });

  testWidgets('recognition errors dismiss the panel without posting', (
    t,
  ) async {
    await start(t);
    final dynamic app = t.state(find.byType(Ledger));
    app.chooseLocale('en');
    await t.pumpAndSettle();
    final g = await hold(t, add);
    owner.speechProgress.value = '晚餐八十';
    await t.pump();
    await g.up();
    reply.completeError(PlatformException(code: 'speech', message: '语音暂不可用'));
    await t.pumpAndSettle();
    expect(strip, findsNothing);
    expect(find.text('Voice input unavailable'), findsOneWidget);
    expect(owner.speechProgress.value, isNull);
    expect(book.records, hasLength(before));
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'first microphone permission never starts a capture after release',
    (t) async {
      await start(t, permission: true);
      await t.longPress(add);
      await t.pumpAndSettle();
      expect(calls, ['holdDictation']);
      expect(strip, findsNothing);
      expect(done, findsNothing);
      expect(book.records, hasLength(before));
    },
  );

  testWidgets(
    'short tap opens normal composer; holding its mic fills in place',
    (t) async {
      await start(t);
      await t.tap(add);
      await t.pumpAndSettle();
      expect(calls, isEmpty);
      final g = await hold(t, mic);
      expect(strip, findsOneWidget);
      expect(find.text('金额'), findsNothing);
      await g.moveBy(const Offset(-104, -20));
      await t.pump();
      expect(find.text('上滑取消'), findsOneWidget);
      await g.up();
      reply.complete('今天早餐八块五');
      await t.pumpAndSettle();
      expect(calls, ['holdDictation', 'finishDictation']);
      expect(done, findsOneWidget);
      expect(book.records, hasLength(before));
      await t.tap(done);
      await t.pumpAndSettle();
      expect(book.records.values.last.raw, 850);
    },
  );

  testWidgets('horizontal drag from plus stays navigation, never records', (
    t,
  ) async {
    await start(t);
    await t.drag(add, const Offset(115, 0));
    await t.pumpAndSettle();
    expect(calls, isEmpty);
    expect(owner.tab, isNot(0));
    expect(done, findsNothing);
  });
}
