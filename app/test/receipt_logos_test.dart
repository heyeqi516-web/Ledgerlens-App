import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;

void main() {
  const transparent =
      'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAC0lEQVR4nGNgQAcAABIAAXfx+gAAAAAASUVORK5CYII=';
  for (final classic in [true, false]) {
    for (final night in [true, false]) {
      testWidgets(
        'transparent ticket logos have separate opaque plates (classic=$classic, dark=$night)',
        (t) async {
          setBookDay(sampleDay);
          await boot(t, classic: classic, night: night);
          final dynamic host = t.state(find.byType(Overview));
          final book = host.book as LedgerBook;
          final titles = book.on(0).actual.take(3).map((e) => e.title).toList();
          host.change(() {
            for (final title in titles) {
              book.setTitleMark(title, transparent);
            }
          });
          await t.pumpAndSettle();
          final expected = BrandTile.stored(transparent, 42).image;
          final marks = find.descendant(
            of: find.byKey(const Key('deck')),
            matching: find.byWidgetPredicate(
              (w) => w is BrandTile && w.image == expected,
            ),
          );
          expect(marks.evaluate().length, greaterThanOrEqualTo(2));
          final plates = find.ancestor(
            of: marks,
            matching: find.byWidgetPredicate((w) {
              if (w is! Container || w.decoration is! BoxDecoration) {
                return false;
              }
              final box = w.decoration as BoxDecoration;
              return box.color == Colors.white &&
                  box.borderRadius != null &&
                  w.constraints?.maxWidth == (classic ? 59 : 62);
            }),
          );
          expect(plates, findsNWidgets(marks.evaluate().length));
          expect(t.takeException(), isNull);
        },
      );
    }
  }
}
