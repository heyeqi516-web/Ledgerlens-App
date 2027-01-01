import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/main.dart' show ActionIcon, Ledger, Overview, device;
import 'package:material_ui/material_ui.dart';

import 'overview_test.dart' show boot;

Finder _id(String name) => find.byKey(Key(name));

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

// Inspect the serialized TextInput.setClient configuration handed to the
// platform, including defaults inherited through TextFormField.
Future<void> _focus(
  WidgetTester t,
  String key, {
  String locale = 'zh-CN',
}) async {
  final field = _id(key);
  await t.showKeyboard(field);
  await t.pump();
  final input = t.testTextInput;
  final args = input.setClientArgs!;
  expect(args['hintLocales'], [locale], reason: key);
  expect(args['enableSuggestions'], isTrue, reason: key);
  expect(args['autocorrect'], isFalse, reason: key);
  expect(args['enableIMEPersonalizedLearning'], isFalse, reason: key);
  expect(args['obscureText'], isFalse, reason: key);
  expect(
    args['inputType']['name'],
    anyOf('TextInputType.text', 'TextInputType.multiline'),
  );
}

void main() {
  for (final locale in ['zh-CN', 'en']) {
    testWidgets(
      'assistant sends $locale hint and preserves active IME composition',
      (t) async {
        await boot(t, classic: true);
        if (locale == 'en') {
          final dynamic app = t.state(find.byType(Ledger));
          app.chooseLocale('en');
          await t.pumpAndSettle();
        }
        await _tap(
          t,
          find.byWidgetPredicate((w) => w is ActionIcon && w.label == '问助手'),
        );
        await _focus(t, 'assistant-query', locale: locale);
        final input = t.testTextInput;
        expect(input.setClientArgs!['inputAction'], 'TextInputAction.send');
        const composing = TextEditingValue(
          text: 'jintian',
          selection: TextSelection.collapsed(offset: 7),
          composing: TextRange(start: 0, end: 7),
        );
        input.updateEditingValue(composing);
        await t.pump();
        final controller = t
            .widget<TextField>(_id('assistant-query'))
            .controller!;
        expect(controller.value, composing);
        input.enterText('今天花了多少');
        await t.pump();
        expect(controller.text, '今天花了多少');
        expect(controller.value.composing.isValid, isFalse);
        expect(t.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'search, notes and voice correction use Chinese input, no keyboard learning',
    (t) async {
      await boot(t, classic: true);
      await _tap(t, _id('dock-search'));
      await _focus(t, 'global-query');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await _tap(t, _id('tab-2'));
      await _focus(t, 'entry-note');
      await t.enterText(_id('entry-note'), '午餐，和朋友');
      await t.pump();
      expect(find.text('午餐，和朋友'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        device,
        (c) async => c.method == 'holdDictation' ? '早餐八块' : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(device, null));
      await t.longPress(_id('tab-2'));
      await t.pumpAndSettle();
      await _tap(t, find.text('改文字'));
      await _focus(t, 'voice-review-text');
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'account name accepts composition without overriding numeric card digits',
    (t) async {
      await boot(t, classic: true);
      await _tap(t, _id('tab-4'));
      await _tap(
        t,
        find.byWidgetPredicate((w) => w is ActionIcon && w.label == '添加账户'),
      );
      await _focus(t, 'bank-name');
      await t.showKeyboard(_id('bank-tail'));
      await t.pump();
      final args = t.testTextInput.setClientArgs!;
      expect(args['hintLocales'], isNull);
      expect(args['inputType']['name'], 'TextInputType.number');
    },
  );
  testWidgets(
    'service token remains a password field without any locale hint',
    (t) async {
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(device, (c) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(device, null));
      await boot(t, classic: true);
      final dynamic host = t.state(find.byType(Overview));
      host.prefs['provider'] = 'deepseek';
      await _tap(t, _id('dock-search'));
      await t.enterText(_id('global-query'), '助手设置');
      await t.pumpAndSettle();
      await _tap(t, _id('action-助手设置'));
      await _tap(t, _id('assistant-key'));
      await t.showKeyboard(_id('service-input-token'));
      final args = t.testTextInput.setClientArgs!;
      expect(args['hintLocales'], isNull);
      expect(args['obscureText'], isTrue);
      expect(args['enableSuggestions'], isFalse);
      expect(args['enableIMEPersonalizedLearning'], isFalse);
    },
  );
}
