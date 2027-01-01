import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show Overview;
import 'package:ledger/period.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;

void main() {
  setUp(() => setBookDay(sampleDay));
  final dates = {'start': stamp(dateAt(0)), 'end': stamp(dateAt(0))};
  test('summary grant does not allow reading rows, accounts, notes or proposing edits', () {
    final b = LedgerBook();
    final r = LedgerReview(b, details: false);
    final result = r.request('summary', dates);
    expect(result['expenseMinor'], 6650);
    expect(jsonEncode(result), isNot(contains('微信钱包')));
    for (final tool in [
      'entries',
      'categories',
      'propose',
      'apply',
      'delete',
    ]) {
      expect(
        () => r.request(tool, tool == 'entries' ? dates : {}),
        throwsFormatException,
      );
    }
    expect(
      () => r.request('summary', {...dates, 'start': '2001-12-31'}),
      throwsFormatException,
    );
  });
  test('only the phone can approve a batch, preserving balance and original fields through reload', () {
    final b = LedgerBook.blank();
    b.accounts.add(Account('a', 'private', 10000));
    final e = b.postEntry(
      const Entry(
        0,
        '10:30',
        '打车',
        1500,
        Kind.food,
        account: 'a',
        categoryId: 'food',
        note: 'private note',
      ),
    );
    final r = LedgerReview(b, details: true);
    final edit = {'id': e.id, 'category': 'train', 'excludeBudget': true};
    final batch = {
      'changes': [edit],
    };
    expect(() => r.request('propose', batch), throwsFormatException);
    final rows = r.request('entries', dates);
    expect(jsonEncode(rows), isNot(contains('private')));
    for (final bad in [
      {...edit, 'fen': 20},
      {...edit, 'account': 'x'},
      {...edit, 'category': 'missing'},
      {...edit, 'category': 'pay'},
      {'id': 'bad'},
      edit,
    ]) {
      expect(
        () => r.request('propose', {
          'changes': [edit, bad],
        }),
        throwsFormatException,
      );
      expect(r.pending, isEmpty);
    }
    r.request('propose', batch);
    expect(b.records[e.id], same(e));
    expect(() => r.request('apply', {}), throwsFormatException);
    r.reject();
    expect(() => r.acceptOnPhone(), throwsFormatException);
    r.request('propose', batch);
    b.touch();
    expect(() => r.acceptOnPhone(), throwsFormatException);
    expect(b.records[e.id], same(e));
    r.reject();
    r.request('propose', batch);
    r.acceptOnPhone();
    expect(() => r.acceptOnPhone(), throwsFormatException);
    final copy = decodeBook(encodeBook(b));
    expect(copy.balance('a'), 8500);
    expect(copy.records.length, 1);
    final saved = copy.records[e.id]!;
    expect(saved.categoryId, 'train');
    expect(saved.excludeBudget, isTrue);
    expect(saved.kind, Kind.train);
    expect(saved.note, 'private note');
    expect(saved.time, e.time);
  });
  test(
    'offline summary explains major spending and respects the privacy lock',
    () {
      final b = LedgerBook();
      final reply = b.answer('本月小结');
      expect(reply.text, contains('主要支出'));
      expect(reply.text, contains('结余'));
      expect(reply.rows, isNotEmpty);
      expect(b.answer('本月小结', hidden: true).rows, isEmpty);
      expect(b.answer('电脑 MCP 怎么连').action, '电脑助手');
    },
  );
  const channel = MethodChannel('dev.sierror.ledger/link');
  const codec = StandardMethodCodec();
  Finder key(String s) => find.byKey(Key(s));
  Future<void> open(WidgetTester t) async {
    await boot(t, classic: true);
    await t.tap(key('tab-4'));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.settings_outlined));
    await t.pumpAndSettle();
    await t.ensureVisible(key('phone-agent'));
    await t.pumpAndSettle();
    await t.tap(key('phone-agent'));
    await t.pumpAndSettle();
  }

  testWidgets(
    'Android partial edge swipe moves the settings route and cancellation restores it',
    (t) async {
      await open(t);
      final messenger = t.binding.defaultBinaryMessenger;
      Future<void> event(String name, [double? progress]) async {
        await messenger.handlePlatformMessage(
          'flutter/backgesture',
          codec.encodeMethodCall(
            MethodCall(
              name,
              progress == null
                  ? null
                  : {
                      'touchOffset': <double>[4, 360],
                      'x': 100.0,
                      'y': 360.0,
                      'progress': progress,
                      'swipeEdge': 0,
                    },
            ),
          ),
          (_) {},
        );
        await t.pump();
      }

      final target = key('link-start');
      final before = t.getTopLeft(target);
      await event('startBackGesture', 0);
      await event('updateBackGestureProgress', .55);
      await t.pumpAndSettle();
      expect(t.getTopLeft(target).dx, greaterThan(before.dx));
      final cancel = t.getTopLeft(target).dx;
      await event('cancelBackGesture');
      await t.pump(const Duration(milliseconds: 24));
      expect(t.getTopLeft(target).dx, inExclusiveRange(before.dx, cancel));
      await t.pumpAndSettle();
      expect(t.getTopLeft(target), before);
      await event('startBackGesture', 0);
      await event('updateBackGestureProgress', .6);
      final released = t.getTopLeft(target).dx;
      await event('commitBackGesture');
      expect(t.getTopLeft(target).dx, closeTo(released, .5));
      await t.pump(const Duration(milliseconds: 32));
      expect(t.getTopLeft(target).dx, greaterThan(released));
      await t.pumpAndSettle();
      expect(target, findsNothing);
      expect(key('phone-agent'), findsOneWidget);
    },
  );
  testWidgets(
    'approval, preview, saving, redaction and teardown over the Android channel',
    (t) async {
      final messenger = t.binding.defaultBinaryMessenger;
      int stops = 0;
      messenger.setMockMethodCallHandler(channel, (c) async {
        if (c.method == 'start') {
          return '192.168.0.1/0123456789abcdef0123456789abcdef';
        }
        stops++;
        return null;
      });
      Future<dynamic> receive(String method, dynamic args) {
        final answer = Completer<dynamic>();
        unawaited(
          messenger.handlePlatformMessage(
            channel.name,
            codec.encodeMethodCall(MethodCall(method, args)),
            (bytes) => answer.complete(
              bytes == null ? null : codec.decodeEnvelope(bytes),
            ),
          ),
        );
        return answer.future;
      }

      Future<dynamic> request(String method, Map args) =>
          receive('request', jsonEncode({'method': method, 'args': args}));
      await open(t);
      final dynamic host = t.state(find.byType(Overview, skipOffstage: false));
      final b = host.book as LedgerBook;
      await t.tap(key('link-start'));
      await t.pumpAndSettle();
      expect(await request('entries', dates), isNull);
      final pair = receive('pair', {'ip': '192.168.0.4', 'code': '654321'});
      await t.pumpAndSettle();
      expect(find.text('654321'), findsOneWidget);
      await t.tap(key('allow-details'));
      await t.pumpAndSettle();
      expect(await pair, 'ok');
      final data = jsonDecode(await request('entries', dates));
      final row = (data['result']['entries'] as List).firstWhere(
        (e) => e['editable'] && e['flow'] == 'expense',
      );
      final id = row['id'];
      final old = b.records[id]!;
      await request('propose', {
        'changes': [
          {'id': id, 'excludeBudget': !old.excludeBudget},
        ],
      });
      await t.pumpAndSettle();
      expect(b.records[id], same(old));
      await t.tap(key('review-approve'));
      await t.pumpAndSettle();
      expect(b.records[id]!.excludeBudget, !old.excludeBudget);
      expect(
        jsonDecode(await request('status', {}))['result']['state'],
        'saved',
      );
      host.change(() {
        host.hidden = true;
      });
      await t.pumpAndSettle();
      expect(await request('summary', dates), isNull);
      expect(key('link-start'), findsNothing);
      expect(stops, greaterThan(0));
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );
}
