import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/services.dart';
import 'package:ledger/storage.dart';

void main() {
  final fails = throwsA(isA<ServiceFailure>());
  test(
    'no external call can leave the app without a per-service opt-in',
    () async {
      int sent = 0, keys = 0;
      final online = OnlineServices(
        {},
        transport: (u, h, b) async {
          sent++;
          return {};
        },
        token: (s) async {
          keys++;
          return 'fake';
        },
      );
      await expectLater(online.quotes(Online.fiat), fails);
      await expectLater(online.quotes(Online.coins), fails);
      await expectLater(online.latest('demo/ledger'), fails);
      await expectLater(online.models(), fails);
      expect((sent, keys), (0, 0));
    },
  );
  test('rate cooldown, manual precedence, restoration and historical rate snapshot', () async {
    int sent = 0;
    DateTime now = DateTime(2026, 12, 29);
    final prefs = <String, dynamic>{};
    final online = OnlineServices(
      prefs,
      clock: () => now,
      transport: (url, h, b) async {
        expect(url.toString(), 'https://open.er-api.com/v6/latest/CNY');
        expect(h, isEmpty);
        expect(b, isNull);
        sent++;
        return {
          'result': 'success',
          'base_code': 'CNY',
          'rates': {
            'CNY': 1,
            'USD': 0.125,
            'JPY': 20,
            'EUR': -10,
            'BTC': 1,
            'XXX': 1,
          },
        };
      },
    )..setAllowed(Online.fiat, true);
    final b = LedgerBook.blank();
    b.rates['USD'] = const Quote(7000000, '', '手动', manual: true);
    b.accounts.add(Account('us', 'USD', 5000, unit: 'USD'));
    b.add(
      const Entry(
        0,
        '08:00',
        '票',
        7000,
        Kind.train,
        unit: 'USD',
        account: 'us',
        nativeAmount: 1000,
      ),
    );
    expect(await online.update(Online.fiat, b), 1);
    expect(b.rate('USD'), 7000000);
    expect(b.rate('BTC'), isNull);
    expect(b.rate('JPY'), 50000);
    expect(b.rate('EUR'), isNull);
    expect(online.useOnline(b, 'USD'), true);
    expect(b.position().net, 32000);
    expect(b.records.values.single.fen, 7000);
    b.base = 'USD';
    expect(b.showTotal(800), r'$1.00');
    now = now.add(const Duration(hours: 19, minutes: 59));
    expect(await online.update(Online.fiat, b), 0);
    now = now.add(const Duration(minutes: 1));
    expect(await online.update(Online.fiat, b), 2);
    expect(sent, 2);
    expect(Library.preview(Library.export(b)).rate('USD'), 8000000);
  });
  test('invalid data and a revoked in-flight request leave cached quotes untouched', () async {
    final b = LedgerBook.blank();
    b.rates['BTC'] = const Quote(700000000000, '', 'test');
    DateTime now = DateTime(2026, 12, 29);
    final gate = Completer<Json>();
    final online = OnlineServices(
      {},
      clock: () => now,
      transport: (url, h, b) => gate.future,
    )..setAllowed(Online.coins, true);
    final task = online.update(Online.coins, b);
    await Future<void>.delayed(Duration.zero);
    online.setAllowed(Online.coins, false);
    online.setAllowed(Online.coins, true);
    gate.complete({
      'bitcoin': {'cny': 900000},
    });
    await expectLater(task, fails);
    expect(b.rate('BTC'), 700000000000);
    expect(online.due(Online.coins, b.options), isFalse);
    now = now.add(const Duration(minutes: 21));
    expect(online.due(Online.coins, b.options), isTrue);
    final rejected = OnlineServices(
      online.prefs,
      transport: (url, h, b) async => {
        'bitcoin': {'cny': -1},
      },
    );
    await expectLater(rejected.update(Online.coins, b, manual: true), fails);
    expect(b.rate('BTC'), 700000000000);
  });
  test('model list never contains a ledger, custom endpoint isolation, exact chat payload', () async {
    final b = LedgerBook();
    b.options['questions'] = [
      {'ask': 'earlier'},
    ];
    final payload = promptPreview(b, '本月合计？');
    final text = jsonEncode(payload);
    for (final secret in ['银行卡', '6286', '小满食堂', 'earlier', '账本编号', '交通卡']) {
      expect(text, isNot(contains(secret)));
    }
    final scopes = <String>[];
    final prefs = <String, dynamic>{
      'provider': 'custom',
      'customRoot': 'https://mock.example/v1/',
      'model.custom': 'mock',
    };
    final online = OnlineServices(
      prefs,
      token: (s) async {
        scopes.add(s);
        return 'never-log';
      },
      transport: (url, h, body) async {
        expect(h['Authorization'], 'Bearer never-log');
        if (url.path.endsWith('/models')) {
          expect(body, isNull);
          expect(url.hasQuery, isFalse);
          return {
            'data': [
              {'id': 'mock'},
            ],
          };
        }
        expect(url.path, '/v1/chat/completions');
        expect(jsonDecode(body!['messages'][1]['content']), payload);
        return {
          'choices': [
            {
              'message': {'content': '示例回复'},
            },
          ],
        };
      },
    )..setAllowed(Online.chat, true);
    expect(await online.models(), ['mock']);
    expect(await online.answerOnline(payload), '示例回复');
    expect(scopes.toSet(), {'chat:https://mock.example/v1'});
    prefs['customRoot'] = 'https://different.example/v1';
    await online.models();
    expect(scopes.last, 'chat:https://different.example/v1');
    expect(jsonEncode(prefs), isNot(contains('never-log')));
    expect(
      () => fixedRoot('http://example.com'),
      throwsA(isA<ServiceFailure>()),
    );
    expect(
      () => fixedRoot('https://example.com/api?key=a'),
      throwsA(isA<ServiceFailure>()),
    );
    expect(
      () => fixedRoot('https://foo@example.com/api'),
      throwsA(isA<ServiceFailure>()),
    );
  });
  test('release sources stay on the configured public repository', () async {
    final online = OnlineServices(
      {},
      transport: (url, h, body) async {
        expect(url.host, 'api.github.com');
        expect(body, isNull);
        return {
          'tag_name': 'v0.11.10',
          'html_url': 'https://example.org/ignored',
        };
      },
    )..setAllowed(Online.updates, true);
    expect(newerVersion('v0.11.10', '0.9.99'), true);
    expect(newerVersion('1.0.0-dev', '0.5.0'), false);
    await expectLater(online.latest('../repo'), fails);
    expect(
      (await online.latest('test/ledger')).url,
      'https://github.com/test/ledger/releases/tag/v0.11.10',
    );
  });

  test('public price units, half-up decimal micros and per-coin dates match the source', () async {
    final requests = <Uri>[];
    final now = DateTime.utc(2026, 12, 29);
    final epoch = now.millisecondsSinceEpoch ~/ 1000;
    final book = LedgerBook.blank();
    book.rates['ETH'] = const Quote(8100000, '2026-01-01', '手动', manual: true);
    final service =
        OnlineServices(
            {},
            clock: () => now,
            transport: (uri, headers, body) async {
              requests.add(uri);
              expect(headers, isEmpty);
              expect(body, isNull);
              if (uri.host == 'open.er-api.com') {
                return {
                  'result': 'success',
                  'base_code': 'CNY',
                  'time_last_update_unix': epoch - 3600,
                  'rates': {
                    'CNY': 1,
                    'USD': .125,
                    'JPY': 20,
                    'KRW': 200,
                    'MYR': .625,
                    'BTC': 999,
                    'EUR': double.infinity,
                  },
                };
              }
              return {
                'bitcoin': {
                  'cny': 324212.3456789,
                  'last_updated_at': epoch - 180,
                },
                'ethereum': {'cny': 32000.0, 'last_updated_at': epoch - 30},
                'tether': {'cny': 6.691604},
                'dogecoin': {'cny': .1250005, 'last_updated_at': epoch - 60},
                'solana': {'cny': double.nan},
                'binancecoin': {'cny': 1e-9},
              };
            },
          )
          ..setAllowed(Online.fiat, true)
          ..setAllowed(Online.coins, true);
    addTearDown(service.close);
    expect(await service.update(Online.fiat, book), 4);
    expect(await service.update(Online.coins, book), 3);
    expect(requests.first.toString(), 'https://open.er-api.com/v6/latest/CNY');
    expect(requests.last.host, 'api.coingecko.com');
    expect(requests.last.path, '/api/v3/simple/price');
    expect(requests.last.queryParameters, {
      'ids': coinIds.values.join(','),
      'vs_currencies': 'cny',
      'precision': 'full',
      'include_last_updated_at': 'true',
    });
    expect(book.convert(100, 'USD'), 800);
    expect(book.convert(1, 'JPY'), 5);
    expect(book.convert(100, 'KRW'), 50);
    expect(book.convert(100, 'MYR'), 160);
    expect(book.convert(100000000, 'BTC'), 32421235);
    expect(book.rate('DOGE'), 125001);
    expect(book.rate('USDT'), 6691604);
    expect(book.rate('SOL'), isNull);
    expect(book.rate('BNB'), isNull);
    expect(LedgerRate(book, 'BTC').display(exact: true), '324212.345679');
    expect(LedgerRate(book, 'JPY').display(), '0.0500');
    expect(book.rate('ETH'), 8100000);
    expect(service.useOnline(book, 'ETH'), isTrue);
    expect(book.rate('ETH'), 32000000000);
    for (final (code, lag) in [
      ('USD', 3600),
      ('BTC', 180),
      ('ETH', 30),
      ('DOGE', 60),
      ('USDT', 0),
    ]) {
      final iso = now.subtract(Duration(seconds: lag)).toIso8601String();
      expect(book.rates[code]!.date, iso, reason: code);
      expect(book.options['cached.$code']['date'], iso, reason: code);
    }
  });

  test('a failed public quote refresh keeps history, existing quotes, manual overrides and the other service intact', () async {
    for (final broken in [Online.fiat, Online.coins]) {
      final book = LedgerBook.showcase();
      final before = Library.export(book), revision = book.revision;
      final currency = broken == Online.fiat ? 'USD' : 'BTC';
      final quote = book.rates[currency]!;
      book.options['cached.$currency'] = {
        'micros': quote.micros,
        'date': quote.date,
        'from': quote.from,
      };
      book.options['success.${broken.name}'] = '2025-12-31T23:59:00Z';
      book.rates[currency] = const Quote(
        7700000,
        '2026-01-01',
        '手动',
        manual: true,
      );
      final snapshot = Library.export(book);
      expect(snapshot, isNot(before));
      final price = Map<String, Quote>.of(book.rates);
      final metadata = jsonEncode(book.options);
      final service =
          OnlineServices(
              {},
              transport: (uri, h, body) async {
                if ((uri.host == 'open.er-api.com') ==
                    (broken == Online.fiat)) {
                  throw const ServiceFailure('模拟网络不可用');
                }
                return uri.host == 'open.er-api.com'
                    ? {
                        'result': 'success',
                        'base_code': 'CNY',
                        'rates': {'CNY': 1, 'USD': .125},
                      }
                    : {
                        'bitcoin': {'cny': 345678},
                      };
              },
            )
            ..setAllowed(Online.fiat, true)
            ..setAllowed(Online.coins, true);
      addTearDown(service.close);
      await expectLater(service.update(broken, book, manual: true), fails);
      expect(book.revision, revision);
      expect(book.rates, price);
      expect(Library.export(book), snapshot);
      expect(
        jsonEncode(
          Map<String, dynamic>.of(book.options)
            ..remove('attempt.${broken.name}'),
        ),
        metadata,
      );
      final other = broken == Online.fiat ? Online.coins : Online.fiat;
      expect(await service.update(other, book, manual: true), 1);
      expect(book.rates[currency], same(price[currency]));
      expect(
        book.rate(other == Online.fiat ? 'USD' : 'BTC'),
        other == Online.fiat ? 8000000 : 345678000000,
      );
    }
  });
}
