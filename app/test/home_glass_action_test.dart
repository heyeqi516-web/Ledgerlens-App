import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart' show LedgerBook;
import 'package:ledger/main.dart' show ActionIcon;
import 'package:material_ui/material_ui.dart';

import 'classic_ui_test.dart' show openAction;
import 'posting_test.dart' show tap;
import 'setup_checklist_test.dart' show mount;
import 'overview_test.dart' show boot;
import 'studio_harness.dart' show id, back, ownerOf;

final _search = id('dock-search');
final _assistant = find.byWidgetPredicate(
  (w) => w is ActionIcon && w.label == '问助手',
);
double _scale(WidgetTester t) => t
    .widget<Transform>(
      find.descendant(of: _search, matching: find.byType(Transform)).first,
    )
    .transform
    .entry(0, 0);

Future<void> _enableGlass(WidgetTester t) async {
  final host = ownerOf(t);
  host.change(() => host.prefs['dock'] = 1, local: true);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('new installs use simple controls without writing a preference', (
    t,
  ) async {
    await boot(t, classic: true);
    final owner = ownerOf(t);
    expect(owner.prefs.containsKey('dock'), isFalse);
    expect(
      t.element(id('tab-0')).findAncestorWidgetOfExactType<BackdropFilter>(),
      isNull,
    );
    await openAction(t, '全部设置');
    await tap(t, const Key('appearance'));
    expect(
      find.descendant(of: id('control-style'), matching: find.text('简约')),
      findsOneWidget,
    );
    expect(owner.prefs.containsKey('dock'), isFalse);
  });

  testWidgets(
    'saved material identifiers keep the same finish when remounted',
    (t) async {
      for (final code in [0, 1, 2, 3, 4, 0]) {
        await t.pumpWidget(const SizedBox.shrink());
        final prefs = <String, dynamic>{'dock': code, 'pool': true};
        await mount(t, LedgerBook.blank(demo: true), prefs);
        final dock = t.element(id('tab-0'));
        expect(
          dock.findAncestorWidgetOfExactType<BackdropFilter>() != null,
          code == 1,
        );
        expect(prefs['pool'], true);
        expect(prefs['dock'], code);
        expect(t.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'switch simple and glass from the real layout, preserving navigation',
    (t) async {
      await boot(
        t,
        classic: true,
        night: true,
        size: const Size(320, 650),
        scale: 1.4,
      );
      final host = ownerOf(t);
      await openAction(t, '全部设置');
      await tap(t, const Key('appearance'));
      await tap(t, const Key('control-style'));
      final choices = ['简约', '液态玻璃', '青野', '霜露', '金穗'];
      final xs = choices
          .map((name) => t.getCenter(find.text(name).last).dx)
          .toList();
      expect(xs, orderedEquals(xs.toList()..sort()));
      for (final style in ['液态玻璃', '简约']) {
        final chip = find.text(style).last;
        await t.ensureVisible(chip);
        await t.pumpAndSettle();
        await t.tap(chip);
        await t.pumpAndSettle();
        final code = style == '简约' ? 0 : 1;
        expect(host.prefs['dock'], code);
        expect(id('preview-$code'), findsOneWidget);
        expect(t.takeException(), isNull);
      }
      for (int i = 0; i < 4; i++) {
        await back(t);
      }
      expect(id('tab-0'), findsOneWidget);
      expect(
        t.element(id('tab-0')).findAncestorWidgetOfExactType<BackdropFilter>(),
        isNull,
      );
      final hold = await t.startGesture(t.getCenter(_search));
      await t.pump();
      await t.pump(const Duration(milliseconds: 80));
      expect(_scale(t), lessThan(1));
      await hold.cancel();
      await t.pumpAndSettle();
      expect(_scale(t), 1);
      host.change(() {
        host.prefs['dock'] = 1;
      });
      await t.pumpAndSettle();
      expect(
        t.element(id('tab-0')).findAncestorWidgetOfExactType<BackdropFilter>(),
        isNotNull,
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'plus compresses, lifts, then settles after cancellation without navigating',
    (t) async {
      await boot(t, classic: true);
      await _enableGlass(t);
      final plus = id('tab-2');
      final area = t.getRect(plus);
      double lens() => t
          .widget<Transform>(
            find.descendant(of: plus, matching: find.byType(Transform)).first,
          )
          .transform
          .entry(0, 0);
      final tap = await t.startGesture(area.center);
      await t.pump();
      await t.pump(const Duration(milliseconds: 12));
      expect(lens(), lessThan(1));
      await t.pump(const Duration(milliseconds: 98));
      expect(lens(), greaterThan(1.05));
      expect(t.getRect(plus), area);
      await tap.cancel();
      await t.pumpAndSettle();
      expect(lens(), 1);
      expect(id('amount-8'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'glass header moves only its surface, keeps search and assistant actions and their hit regions',
    (t) async {
      await boot(t, classic: true);
      await _enableGlass(t);
      final lens = t.getRect(_search);
      final glyph = find.descendant(
        of: _search,
        matching: find.byIcon(Icons.search_rounded),
      );
      final icon = t.getRect(glyph);
      expect(lens.size, const Size.square(50));
      expect(t.getSize(_assistant), lens.size);
      expect(
        find.descendant(of: _search, matching: find.byType(BackdropFilter)),
        findsNothing,
      );
      final hold = await t.startGesture(lens.center + const Offset(9, -9));
      await t.pump();
      await t.pump(const Duration(milliseconds: 70));
      expect(_scale(t), greaterThan(1));
      expect(t.getRect(glyph), icon);
      expect(t.getRect(_search), lens);
      await hold.cancel();
      await t.pumpAndSettle();
      expect(_scale(t), 1);
      expect(id('global-query'), findsNothing);
      await t.tap(_search);
      await t.pumpAndSettle();
      expect(id('global-query'), findsOneWidget);
      await back(t);
      await t.longPress(_search);
      await t.pumpAndSettle();
      expect(id('direct-全部设置'), findsOneWidget);
      await back(t);
      await t.tap(_assistant);
      await t.pumpAndSettle();
      expect(id('assistant-query'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'glass stays still during power saving or reduced motion and uses an opaque high-contrast face',
    (t) async {
      await boot(
        t,
        classic: true,
        night: true,
        size: const Size(320, 645),
        scale: 1.4,
      );
      await _enableGlass(t);
      final host = ownerOf(t);
      Future<void> checkStill() async {
        final gesture = await t.startGesture(t.getCenter(_search));
        await t.pump();
        await t.pump(const Duration(milliseconds: 115));
        expect(_scale(t), 1);
        await gesture.cancel();
        await t.pumpAndSettle();
      }

      host.powerSave.value = true;
      await t.pumpAndSettle();
      await checkStill();
      host.powerSave.value = false;
      host.change(() {
        host.reduced = true;
      });
      await t.pumpAndSettle();
      await checkStill();
      host.change(() {
        host.reduced = false;
      });
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(highContrast: true);
      await t.pumpAndSettle();
      await checkStill();
      final face =
          t
                  .widget<DecoratedBox>(
                    find
                        .descendant(
                          of: _search,
                          matching: find.byType(DecoratedBox),
                        )
                        .first,
                  )
                  .decoration
              as BoxDecoration;
      expect(face.color, Colors.black);
      expect(face.border, isNotNull);
      host.change(() {
        host.prefs['dock'] = 2;
      });
      await t.pumpAndSettle();
      expect(
        find.descendant(of: _search, matching: find.byType(Transform)),
        findsNothing,
      );
      expect(t.takeException(), isNull);
    },
  );
}
