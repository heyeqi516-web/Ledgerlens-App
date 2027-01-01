import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show ClassicStatement, Overview;
import 'package:ledger/period.dart';
import 'package:ledger/statement_import.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;

void main() {
  setUp(() => setBookDay(sampleDay));
  test(
    'period comparison includes retired categories without inflating totals',
    () {
      final b = LedgerBook.showcase();
      final r = ClassicStatement(
        b,
        SpendingIndex(b.all),
        b.rangeFor(Period.month),
      );
      final all = b.changes(
        r.rows,
        r.before,
        posted: true,
        includePreviousOnly: true,
      );
      expect(all.singleWhere((g) => g.label == '旅行').previous, 69150);
      expect(all.singleWhere((g) => g.label == '旅行').rows, isEmpty);
      expect(all.expand((g) => g.rows), unorderedEquals(r.rows));
      expect(all.expand((g) => g.before), unorderedEquals(r.before));
      expect(all.map((g) => g.label).toSet(), hasLength(all.length));
      expect(r.difference.value, -12378);
      expect(b.changes([], r.before, includePreviousOnly: true), isNotEmpty);
      expect(b.changes([], r.before), isEmpty);
    },
  );
  test('the example in the import prompt can be imported unchanged', () {
    final example = statementPrompt
        .split('\n')
        .singleWhere((s) => s.startsWith('{'));
    expect(jsonDecode(example)['transactions'], hasLength(1));
    final r = StatementPreview.read(LedgerBook.showcase(), example);
    expect(r.rejected, 0);
    expect(r.entries.single.fen, 1230);
    expect(r.entries.single.account, isEmpty);
  });
  testWidgets(
    'return to today stays clear of the scale and does not change records',
    (t) async {
      await boot(t, classic: true);
      final dynamic o = t.state(find.byType(Overview));
      final rev = o.book.revision;
      final action = find.byKey(const Key('today-ticket'));
      final ruler = find.byKey(const Key('ruler'));
      expect(action, findsNothing);
      await t.fling(find.byKey(const Key('deck')), const Offset(194, 0), 2500);
      await t.pumpAndSettle();
      expect(o.day, -1);
      expect(action, findsOneWidget);
      expect(t.getRect(action).bottom, lessThan(t.getRect(ruler).top - 32));
      await t.tap(action);
      await t.pumpAndSettle();
      expect(o.day, 0);
      expect(action, findsNothing);
      expect(o.book.revision, rev);
      await t.tap(ruler);
      await t.pumpAndSettle();
      expect(o.tab, 0);
      expect(o.day, 0);
      expect(t.takeException(), isNull);
    },
  );
}
