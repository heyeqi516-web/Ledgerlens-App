import 'dart:io' show stdout;

import 'package:ledger/book.dart';

// In-memory query cost only. This excludes rendering and index warm-up.

void main() {
  setBookDay(sampleDay);
  final book = LedgerBook.blank();
  for (var i = 0; i < 20000; ++i) {
    book.add(
      Entry(
        -i ~/ 20,
        '10:00',
        i % 4 == 0 ? '瑞幸咖啡' : '超市$i',
        i % 4 == 0 ? 990 : 1850,
        Kind.market,
        categoryId: 'market',
        account: '',
      ),
    );
  }
  final index = FinderIndex(book);
  if (book.all.length != 20000) throw StateError('Fixture incomplete');
  void measure(String label, int Function() fn) {
    final elapsed = <int>[];
    for (var i = 0; i < 15; ++i) {
      final watch = Stopwatch()..start();
      final result = fn();
      watch.stop();
      if (result != 5000) throw StateError('$label: $result');
      if (i >= 4) elapsed.add(watch.elapsedMicroseconds);
    }
    elapsed.sort();
    stdout.writeln('$label median ${elapsed[elapsed.length ~/ 2]} us');
  }

  measure('amount', () => index.filter('9.90').length);
  measure('shop', () => index.quick('瑞幸', hide: false).length);
}
