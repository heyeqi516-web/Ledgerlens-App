import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/period.dart' show DaySpan, SpendingIndex;
import 'package:ledger/main.dart' show device, Overview, ledgerLocales;
import 'package:ledger/services.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));
  final rejects = throwsA(isA<ServiceFailure>());

  test(
    'base currency, direct prices and reciprocal edits preserve booked amounts',
    () {
      final book = LedgerBook.showcase();
      final old = {for (final e in book.all) e.id: e.fen};
      final online = OnlineServices({});
      final now = DateTime.utc(2026, 12, 29);
      String display(String code) => LedgerRate(book, code).display();
      expect(display('USD'), '6.692');
      expect(display('EUR'), '7.143');
      expect(display('JPY'), '0.0412');
      expect(display('SOL'), '402.63');
      expect(display('BTC'), '328,906');
      book.base = 'USD';
      expect(display('EUR'), '1.067');
      final pending = LedgerRate(book, 'EUR');
      expect(LedgerRate(book, 'CNY').replace('0.125', now), isTrue);
      expect(book.rate('CNY'), 1000000);
      expect(book.rate('USD'), 8000000);
      expect(pending.replace('1.5', now), isFalse);
      expect(online.useOnline(book, 'USD'), isTrue);
      expect(book.rate('USD'), 6691604);
      expect(book.rates['USD']!.from, '示例');
      expect(LedgerRate(book, 'EUR').replace('1.5', now), isTrue);
      expect(book.rate('EUR'), 10037406);
      expect({for (final e in book.all) e.id: e.fen}, old);
    },
  );

  test('manual price parser keeps six-place base precision and rejects stale edits', () {
    final book = LedgerBook.showcase();
    final quote = LedgerRate(book, 'USD');
    final now = DateTime.utc(2026, 12, 29);
    for (final bad in [
      '',
      '1e6',
      '0',
      '-1',
      '0.0000001',
      '1,002.15',
      '99/9',
      'Infinity',
      '99999999999999999999999',
    ]) {
      expect(quote.replace(bad, now), isFalse, reason: bad);
    }
    expect(quote.replace('6.000001', now), isTrue);
    expect(book.rate('USD'), 6000001);
    expect(LedgerRate(book, 'USD').display(exact: true), '6.000001');
    expect(quote.replace('5.20', now), isFalse);
    expect(LedgerRate(book, 'CNY').parse('2.00'), isNull);
    expect(LedgerRate(book, 'XXX').parse('2.00'), isNull);
    book.options['cached.USD'] = {'micros': -1, 'date': '2026-12-29'};
    expect(OnlineServices({}).useOnline(book, 'USD'), isFalse);
    expect(book.rate('USD'), 6000001);
  });

  test(
    'catalog discovery stays with each selected service and scheme',
    () async {
      for (final endpoint in [
        for (final p in providers.values)
          if (p.root.isNotEmpty) p.root,
        'https://mock.example.com/v1beta/openai',
        'https://openrouter.ai.example/api/v1',
      ]) {
        final google = endpoint == providers['gemini']!.root;
        final router = endpoint == providers['router']!.root;
        var requests = 0;
        final online = OnlineServices(
          {},
          transport: (uri, headers, body) async {
            requests++;
            expect(body, isNull);
            expect(uri.origin, Uri.parse(endpoint).origin);
            if (google) {
              expect(uri.path, '/v1beta/models');
              expect(uri.queryParameters, {'pageSize': '1000'});
              expect(headers, {'x-goog-api-key': 'draft-key'});
              return {
                'models': [
                  {
                    'name': 'models/fast',
                    'supportedGenerationMethods': ['generateContent'],
                  },
                  {
                    'name': 'models/embedding-only',
                    'supportedGenerationMethods': ['embedContent'],
                  },
                  {'name': 'models/prefix-draft-key'},
                ],
              };
            }
            expect(headers, {'Authorization': 'Bearer draft-key'});
            expect(
              uri.toString(),
              router ? '$endpoint/models/user' : '$endpoint/models',
            );
            return {
              'data': [
                {'id': 'fast'},
                {'id': 'fast'},
              ],
            };
          },
        )..setAllowed(Online.chat, true);
        final models = await online.probeModels(
          endpoint,
          candidate: 'draft-key',
        );
        expect(models, ['fast']);
        expect(requests, 1);
      }
    },
  );

  test(
    'catalog lookup cancels on dismissal while reading a saved key',
    () async {
      final available = Completer<String?>();
      var selected = true;
      var requests = 0;
      final service = OnlineServices(
        {},
        token: (_) => available.future,
        transport: (_, _, _) async {
          requests++;
          return {};
        },
      )..setAllowed(Online.chat, true);
      final future = service.probeModels(
        'https://mock.example/v1',
        selected: () => selected,
      );
      selected = false;
      available.complete('fixture-key');
      await expectLater(future, throwsA(isA<ServiceCancelled>()));
      expect(requests, 0);
    },
  );

  test(
    'a provisional key can query only the selected HTTPS model list',
    () async {
      var sent = 0, reads = 0;
      final prefs = <String, dynamic>{};
      final online = OnlineServices(
        prefs,
        token: (scope) async {
          reads++;
          return null;
        },
        transport: (url, headers, body) async {
          sent++;
          expect(url.toString(), 'https://mock.example/v1/models');
          expect(headers, {'Authorization': 'Bearer draft-only'});
          expect(body, isNull);
          return {
            'data': [
              {'id': 'z'},
              {'id': 'chat/standard'},
              {'id': 'z'},
              {'id': 123},
              {'id': 'contains whitespace'},
              {'id': 'prefix/draft-only'},
              {'id': 'bad\nid'},
            ],
          };
        },
      );
      const endpoint = 'https://mock.example/v1/chat/completions/';
      await expectLater(
        online.probeModels(endpoint, candidate: 'draft-only'),
        rejects,
      );
      expect(sent, 0);
      online.setAllowed(Online.chat, true);
      for (final bad in [
        'http://mock.example/v1',
        'https://user@mock.example/v1',
        'https://mock.example/v1?k=1',
        'https://mock.example/%0D%0A',
        'https://mock.example/v1%2Ffoo',
        r'https://mock.example\host/v1',
      ]) {
        await expectLater(
          online.probeModels(bad, candidate: 'draft-only'),
          rejects,
        );
      }
      await expectLater(
        online.probeModels(endpoint, candidate: 'draft\nonly'),
        rejects,
      );
      expect(await online.probeModels(endpoint, candidate: 'draft-only'), [
        'chat/standard',
        'z',
      ]);
      expect((sent, reads), (1, 0));
      expect(jsonEncode(prefs), isNot(contains('draft-only')));
    },
  );

  test(
    'typed and echoed keys never become chat prompts, answers or model choices',
    () async {
      const dummy = 'demo-token-for-filter';
      final prefs = <String, dynamic>{
        'provider': 'custom',
        'customRoot': 'https://mock.example/v1',
        'model.custom': 'chat',
      };
      int sends = 0, reads = 0;
      final online = OnlineServices(
        prefs,
        token: (_) async {
          reads++;
          return dummy;
        },
        transport: (uri, headers, body) async {
          sends++;
          if (uri.path.endsWith('/models')) {
            return {
              'data': [
                {'id': 'model/$dummy'},
                {'id': 'clean-id'},
              ],
            };
          }
          return {
            'choices': [
              {
                'message': {'content': 'request echo: $dummy'},
              },
            ],
          };
        },
      )..setAllowed(Online.chat, true);
      for (final prompt in [
        '这是 sk-placeholder0123456789',
        'API Key：AIzaabc123456789',
        'Bearer abcdefghijklmnop',
      ]) {
        await expectLater(
          online.answerOnline({'问题': prompt}),
          throwsA(isA<SecretInPrompt>()),
        );
      }
      expect((sends, reads), (0, 0));
      await expectLater(
        online.answerOnline({'问题': '误贴 $dummy'}),
        throwsA(isA<SecretInPrompt>()),
      );
      expect(sends, 0);
      expect(await online.models(), ['clean-id']);
      await expectLater(
        online.answerOnline({'问题': '本月支出？'}),
        throwsA(
          isA<ServiceFailure>().having(
            (e) => e.message,
            'safe error',
            isNot(contains(dummy)),
          ),
        ),
      );
      expect(sends, 2);
      expect(resemblesApiKey('this risk-management-policy'), isFalse);
      expect(jsonEncode(prefs), isNot(contains(dummy)));
    },
  );

  test('closing access or changing the model while unlocking the key cancels the pending request', () async {
    for (final action in ['off', 'close', 'model', 'server']) {
      final gate = Completer<String?>();
      final prefs = <String, dynamic>{
        'provider': 'custom',
        'customRoot': 'https://mock.example/v1',
        'model.custom': 'chat',
      };
      int sent = 0;
      final online = OnlineServices(
        prefs,
        token: (scope) => gate.future,
        transport: (u, h, b) async {
          sent++;
          return {};
        },
      )..setAllowed(Online.chat, true);
      final future = online.answerOnline({'问题': '本月？'});
      await Future<void>.delayed(Duration.zero);
      switch (action) {
        case 'off':
          online.setAllowed(Online.chat, false);
          online.setAllowed(Online.chat, true);
        case 'close':
          online.close();
        case 'model':
          prefs['model.custom'] = 'different';
        case 'server':
          prefs['customRoot'] = 'https://other.example/v1';
      }
      gate.complete('fake');
      await expectLater(future, rejects);
      expect(sent, 0, reason: action);
    }
  });

  test(
    'online replies contain the reviewed fields only, without earlier messages',
    () async {
      final book = LedgerBook.showcase();
      book.options['questions'] = [
        {'ask': 'previous question'},
      ];
      const question = '12月花了多少';
      final payload = promptPreview(book, question, summary: false);
      expect(payload, {'问题': question});
      final categories = promptPreview(
        book,
        question,
        summary: false,
        categories: true,
      );
      expect(categories.keys, unorderedEquals(['问题', '分类支出']));
      final totals = promptPreview(
        book,
        question,
        summary: false,
        finances: true,
      );
      expect(totals.keys, unorderedEquals(['问题', '资产汇总']));
      final prefs = <String, dynamic>{
        'provider': 'deepseek',
        'model.deepseek': 'deepseek-flash',
        'thinking': true,
      };
      final online = OnlineServices(
        prefs,
        token: (scope) async => 'fake',
        transport: (url, headers, body) async {
          expect(body!['thinking'], {'type': 'enabled'});
          expect(body['reasoning_effort'], 'low');
          expect(body['model'], 'deepseek-flash');
          expect(body['messages'], hasLength(2));
          expect(jsonDecode(body['messages'][1]['content']), payload);
          for (final denied in ['招商银行', 'previous question', '支付宝']) {
            expect(jsonEncode(body), isNot(contains(denied)));
          }
          return {
            'choices': [
              {
                'message': {'content': '示例'},
              },
            ],
          };
        },
      )..setAllowed(Online.chat, true);
      expect(await online.answerOnline(payload), '示例');
    },
  );

  test(
    'manual version query is single-use and cancelled by revocation',
    () async {
      final prefs = <String, dynamic>{};
      var requests = 0;
      final gate = Completer<Json>();
      final online = OnlineServices(
        prefs,
        transport: (url, h, b) async {
          expect(
            url.toString(),
            'https://api.github.com/repos/owner/ledger/releases/latest',
          );
          expect(h, isEmpty);
          expect(b, isNull);
          requests++;
          if (requests > 1) return gate.future;
          return {'tag_name': 'v1.0.2', 'html_url': 'https://other.example'};
        },
      );
      const repo = 'owner/ledger';
      await expectLater(online.latest(repo), rejects);
      expect(
        (await online.latest(repo, once: true)).url,
        'https://github.com/owner/ledger/releases/tag/v1.0.2',
      );
      expect(prefs, isEmpty);
      await expectLater(online.latest(repo), rejects);
      final task = online.latest(repo, once: true);
      online.setAllowed(Online.updates, false);
      gate.complete({'tag_name': 'v1.0.3'});
      await expectLater(task, rejects);
      expect(requests, 2);
      expect(online.enabled(Online.updates), isFalse);
    },
  );

  test('oversized manual, cached and online conversions preserve the previous quotes', () async {
    final book = LedgerBook.blank();
    book.accounts.add(Account('dollar', '美元', maxUnits, unit: 'USD'));
    book.rates['USD'] = const Quote(1000000, '2026-12-01', '旧报价');
    book.rates['EUR'] = const Quote(7350000, '2026-12-01', '旧报价');
    final online = OnlineServices(
      {},
      transport: (url, h, b) async => {
        'result': 'success',
        'base_code': 'CNY',
        'rates': {'CNY': 1, 'USD': 0.00000002, 'EUR': 0.125},
      },
    )..setAllowed(Online.fiat, true);
    final before = book.revision;
    expect(book.canValue(), isTrue);
    expect(
      LedgerRate(book, 'USD').replace('50000000', DateTime.utc(2026)),
      isFalse,
    );
    expect(book.options.containsKey('cached.USD'), isFalse);
    book.options['cached.USD'] = {
      'micros': 50000000000000,
      'date': '2026-12-29',
    };
    expect(online.useOnline(book, 'USD'), isFalse);
    await expectLater(online.update(Online.fiat, book, manual: true), rejects);
    expect(book.rate('USD'), 1000000);
    expect(book.rate('EUR'), 7350000);
    expect(book.options.containsKey('cached.EUR'), isFalse);
    expect(book.options.containsKey('success.fiat'), isFalse);
    expect(book.revision, before);
    expect(book.position().net, maxUnits);
    book.rates['EUR'] = const Quote(1, '2026-12-01', '示例');
    expect(book.canValue(reporting: 'EUR'), isFalse);
    expect(book.base, 'CNY');
  });

  test(
    'MYR quotes convert balances and preserve historic native units',
    () async {
      final book = LedgerBook.blank();
      book.accounts.add(Account('myr', '林吉特', 10000, unit: 'MYR'));
      final service = OnlineServices(
        {},
        transport: (url, h, b) async => {
          'result': 'success',
          'base_code': 'CNY',
          'rates': {'CNY': 1, 'MYR': 0.625},
        },
      )..setAllowed(Online.fiat, true);
      await service.update(Online.fiat, book);
      expect(LedgerRate(book, 'MYR').display(), '1.600');
      expect(book.position().net, 16000);
      book.add(
        const Entry(
          0,
          '12:00',
          '午饭',
          1600,
          Kind.food,
          account: 'myr',
          unit: 'MYR',
          nativeAmount: 1000,
        ),
      );
      expect(book.balance('myr'), 9000);
      expect(
        LedgerRate(book, 'MYR').replace('1.605', DateTime.utc(2026)),
        isTrue,
      );
      expect(book.position().net, 14445);
      expect(book.records.values.single.fen, 1600);
      expect(book.records.values.single.raw, 1000);
      expect(book.canValue(reporting: 'MYR'), isTrue);
      book.base = 'MYR';
      expect(book.position().net, 9000);
      expect(book.inBase(1605), 1000);
    },
  );

  test(
    'network permissions and automatic work are independent and revocable',
    () {
      final s = OnlineServices({});
      for (final kind in Online.values) {
        s.setAllowed(kind, true);
      }
      s.prefs.addAll({
        'respondOnline': true,
        'ratesAuto': true,
        'updatesAuto': true,
      });
      expect(s.enabled(Online.updates), isTrue);
      expect(s.enabled(Online.chat), isTrue);
      s.setAllowed(Online.chat, false);
      expect(s.prefs['respondOnline'], isFalse);
      expect(s.enabled(Online.coins), isTrue);
      s.setAllowed(Online.coins, false);
      expect(s.prefs['ratesAuto'], isTrue);
      s.setAllowed(Online.fiat, false);
      expect(s.prefs['ratesAuto'], isFalse);
      expect(s.prefs['updatesAuto'], isTrue);
      s.setAllowed(Online.updates, false);
      expect(s.prefs['updatesAuto'], isFalse);
      expect(s.enabled(Online.icons), isTrue);
      s.setAllowed(Online.icons, false);
      expect(Online.values.any(s.enabled), isFalse);
    },
  );

  Future<List<String>> start(
    WidgetTester t, {
    bool stored = false,
    bool compact = false,
    SendJson? transport,
  }) async {
    final operations = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(device, (call) async {
      if (call.method == 'serviceToken') {
        final action = call.arguments['operation'] as String;
        operations.add(action);
        if (transport != null && action == 'read' && stored) {
          return 'demo-token-for-filter';
        }
        return action == 'exists' ? stored : null;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(device, null));
    await boot(
      t,
      classic: true,
      size: compact ? const Size(320, 674) : const Size(360, 720),
      night: compact,
      scale: compact ? 1.4 : 1,
    );
    if (transport != null) {
      await t.pumpWidget(
        MaterialApp(
          locale: ledgerLocales.first,
          supportedLocales: ledgerLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Overview(
            classic: true,
            transport: transport,
            restart: () {},
            mode: ThemeMode.system,
            changeMode: (_) {},
          ),
        ),
      );
      await t.pumpAndSettle();
    }
    return operations;
  }

  Finder by(String id) => find.byKey(Key(id));
  Future<void> hit(WidgetTester t, String id) async {
    final target = by(id);
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
  }

  Future<void> go(WidgetTester t, String title) async {
    await hit(t, 'dock-search');
    await t.enterText(by('global-query'), title);
    await t.pumpAndSettle();
    await hit(t, 'action-$title');
  }

  Future<void> back(WidgetTester t) async {
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
  }

  testWidgets(
    'dark chat keeps effort in reach with the keyboard and a large font',
    (t) async {
      final ops = await start(t, stored: true, compact: true);
      final dynamic host = t.state(find.byType(Overview));
      host.online.setAllowed(Online.chat, true);
      host.prefs['model.deepseek'] = 'deepseek-flash';
      host.prefs['respondOnline'] = true;
      await go(t, '问助手');
      expect(find.textContaining('按需授权'), findsNothing);
      expect(by('chat-effort'), findsOneWidget);
      final mode = by('chat-mode');
      Color label(String s) => t
          .widget<Text>(find.descendant(of: mode, matching: find.text(s)))
          .style!
          .color!;
      expect(label('在线').computeLuminance(), lessThan(.05));
      expect(label('本机').computeLuminance(), greaterThan(.45));
      final query = by('assistant-query');
      await t.showKeyboard(query);
      t.view.viewInsets = const FakeViewPadding(bottom: 310);
      await t.enterText(query, '下个月房租还有多少？');
      await t.pumpAndSettle();
      expect(by('chat-effort').hitTestable(), findsOneWidget);
      expect(
        t.getCenter(by('chat-effort')).dy,
        closeTo(t.getCenter(query).dy, 3),
      );
      await hit(t, 'chat-effort');
      await t.tap(find.text('最高').last);
      await t.pumpAndSettle();
      expect((host.online as OnlineServices).effort, 'max');
      expect(t.widget<TextField>(query).controller!.text, '下个月房租还有多少？');
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      await t.tap(find.text('本机'));
      await t.pumpAndSettle();
      expect(by('chat-effort'), findsNothing);
      expect(label('本机').computeLuminance(), lessThan(.05));
      expect(ops, everyElement('exists'));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('speech can use a saved provider while questions stay local', (
    t,
  ) async {
    final ops = await start(t, stored: true, compact: true);
    final dynamic host = t.state(find.byType(Overview));
    final service = host.online as OnlineServices;
    service.setAllowed(Online.chat, true);
    service.prefs.addAll({
      'respondOnline': false,
      'model.deepseek': 'deepseek-v4-pro',
      'model.gemini': 'gemini-3.6-flash',
    });
    final assistant = service.assistant;
    await go(t, '全部设置');
    await hit(t, 'speech-settings');
    await hit(t, 'speech-follow');
    await hit(t, 'speech-key');
    expect(by('service-input-token'), findsNothing);
    expect(find.text('移除密钥'), findsNothing);
    await back(t);
    await hit(t, 'speech-provider');
    await hit(t, 'provider-gemini');
    expect(service.speechModel, 'gemini-3.6-flash');
    expect(service.canCleanSpeech, isFalse);
    await hit(t, 'speech-model');
    await hit(t, 'mode-latest');
    expect(service.speechModel, 'gemini-flash-latest');
    expect(service.canCleanSpeech, isFalse);
    expect(
      find.textContaining('generativelanguage.googleapis.com'),
      findsOneWidget,
    );
    await hit(t, 'speech-online');
    expect(service.canCleanSpeech, isTrue);
    expect(service.assistant, assistant);
    expect(service.prefs['respondOnline'], isFalse);
    expect(service.prefs['model.gemini'], 'gemini-3.6-flash');
    expect(by('speech-online'), findsOneWidget);
    await back(t);
    await hit(t, 'speech-settings');
    await hit(t, 'speech-follow');
    expect(service.speechDestination, assistant);
    expect(service.canCleanSpeech, isFalse);
    await hit(t, 'speech-follow');
    expect(service.speechModel, 'gemini-flash-latest');
    expect(service.canCleanSpeech, isFalse);
    expect(ops, everyElement('exists'));
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'independent speech credentials reuse setup without enabling assistant replies',
    (t) async {
      final probes = <String>[];
      await start(
        t,
        transport: (uri, headers, data) async {
          probes.add(uri.toString());
          expect(data, isNull);
          expect(headers['Authorization'], 'Bearer draft-voice-token');
          return {
            'data': [
              {'id': 'gpt-4o-mini'},
            ],
          };
        },
      );
      final keys = <String, String>{};
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(device, (call) async {
            if (call.method != 'serviceToken') return null;
            final scope = call.arguments['scope'] as String;
            if (call.arguments['operation'] == 'write') {
              keys[scope] = call.arguments['value'] as String;
              return true;
            }
            return keys.containsKey(scope);
          });
      final dynamic host = t.state(find.byType(Overview));
      final service = host.online as OnlineServices;
      service.setAllowed(Online.chat, true);
      final assistant = service.assistant;
      await go(t, '全部设置');
      await hit(t, 'speech-settings');
      await hit(t, 'speech-online');
      await hit(t, 'provider-custom');
      await hit(t, 'preset-openai');
      await t.enterText(by('service-input-token'), 'draft-voice-token');
      await hit(t, 'fetch-service-models');
      expect(probes, isEmpty);
      expect(keys, isEmpty);
      await t.tap(find.text('连接').last);
      await t.pumpAndSettle();
      expect(keys, isEmpty);
      await t.tap(find.text('gpt-4o-mini').last);
      await t.pumpAndSettle();
      expect(service.canCleanSpeech, isFalse);
      await hit(t, 'test-service');
      final root = providers['openai']!.root;
      expect(keys, {'chat:$root': 'draft-voice-token'});
      expect(probes, ['$root/models']);
      expect(service.speechDestination.root, root);
      expect(service.speechModel, 'gpt-4o-mini');
      expect(service.canCleanSpeech, isFalse);
      await hit(t, 'speech-online');
      expect(service.canCleanSpeech, isTrue);
      expect(service.assistant, assistant);
      expect(service.prefs['respondOnline'], isNot(true));
      expect(jsonEncode(service.prefs), isNot(contains('draft-voice-token')));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'voice setup lives in settings and its model is independent of chat',
    (t) async {
      final ops = await start(t, stored: true, compact: true);
      final dynamic host = t.state(find.byType(Overview));
      host.online.setAllowed(Online.chat, true);
      host.prefs['model.deepseek'] = 'deepseek-flash';
      host.prefs['respondOnline'] = true;
      await go(t, '全部设置');
      await hit(t, 'speech-settings');
      expect(by('speech-model'), findsNothing);
      await hit(t, 'speech-online');
      expect(host.online.canCleanSpeech, isTrue);
      await hit(t, 'speech-model');
      await hit(t, 'mode-v4');
      expect(host.online.model, 'deepseek-flash');
      expect(host.online.speechModel, 'deepseek-v4-pro');
      expect(host.online.canCleanSpeech, isTrue);
      await hit(t, 'speech-basic');
      expect(host.online.canCleanSpeech, isFalse);
      await back(t);
      await hit(t, 'settings-chat');
      expect(find.text('语音整理'), findsNothing);
      expect(by('speech-model'), findsNothing);
      expect(ops, everyElement('exists'));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'classic network switches allow individual control and full revocation',
    (t) async {
      final calls = await start(t);
      await go(t, '联网');
      expect(by('service-off'), findsNothing);
      expect(by('service-weather'), findsNothing);
      await hit(t, 'net-updates');
      expect(find.text('Ledger 的发布仓库'), findsNothing);
      await hit(t, 'net-fiat');
      await hit(t, 'net-refresh');
      await hit(t, 'net-coins');
      await hit(t, 'net-chat');
      await hit(t, 'net-icons');
      expect(by('net-chat'), findsOneWidget);
      await hit(t, 'service-off');
      expect(by('service-off'), findsNothing);
      await back(t);
      await go(t, '版本与来源');
      expect(by('about-check'), findsOneWidget);
      expect(find.textContaining('GitHub'), findsWidgets);
      expect(calls, isEmpty);
    },
  );

  testWidgets(
    'classic rates can switch base, edit a price and restore the prior quote offline',
    (t) async {
      await start(t);
      await go(t, '汇率与币价');
      await hit(t, 'price-base');
      await hit(t, 'base-MYR');
      expect(find.text('马来西亚林吉特'), findsOneWidget);
      expect(by('price-MYR'), findsNothing);
      await hit(t, 'price-base');
      await hit(t, 'base-USD');
      expect(by('price-CNY'), findsOneWidget);
      expect(by('price-USD'), findsNothing);
      await hit(t, 'price-base');
      await hit(t, 'base-CNY');
      await hit(t, 'price-BTC');
      await hit(t, 'price-key-1');
      await hit(t, 'price-key-2');
      await hit(t, 'price-save');
      expect(find.text('12.000 · 手动'), findsOneWidget);
      await hit(t, 'price-BTC');
      await hit(t, 'price-restore');
      expect(find.text('328,906'), findsOneWidget);
      expect(find.text('12.000 · 手动'), findsNothing);
    },
  );

  for (final (route, hint) in const [
    ('汇率与币价', '点币种可改价或恢复在线报价'),
    ('账单提醒', '先发一条测试通知'),
    ('助手设置', '在本机查询收支'),
    ('数据与备份', '换机或卸载前'),
  ]) {
    testWidgets('$route help is optional, dismissible and read only', (
      t,
    ) async {
      final ops = await start(t, compact: true);
      final dynamic owner = t.state(find.byType(Overview));
      final book = owner.book as LedgerBook;
      final revision = book.revision;
      await go(t, route);
      expect(find.textContaining(hint), findsNothing);
      expect(t.getSize(by('page-help')).shortestSide, greaterThanOrEqualTo(48));
      await hit(t, 'page-help');
      expect(find.textContaining(hint), findsOneWidget);
      await back(t);
      expect(by('page-help'), findsOneWidget);
      expect(find.textContaining(hint), findsNothing);
      expect(book.revision, revision);
      expect(owner.online.enabled(Online.chat), isFalse);
      expect(ops, isNot(contains('read')));
      expect(t.takeException(), isNull);
    });
  }

  testWidgets(
    'assistant selects a fetched ID before saving, without asking twice',
    (t) async {
      final requests = <Uri>[];
      await start(
        t,
        compact: true,
        transport: (uri, headers, body) async {
          requests.add(uri);
          expect(headers, {'Authorization': 'Bearer demo-draft-only'});
          expect(body, isNull);
          return {
            'data': [
              {'id': 'trial-free'},
              {'id': 'trial-premium'},
            ],
          };
        },
      );
      final written = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(device, (call) async {
            if (call.method != 'serviceToken') return null;
            if (call.arguments['operation'] == 'write') {
              written.add(call.arguments['scope'] as String);
              return true;
            }
            return written.isNotEmpty;
          });
      final dynamic host = t.state(find.byType(Overview));
      final service = host.online as OnlineServices;
      service.setAllowed(Online.chat, true);
      await go(t, '助手设置');
      await hit(t, 'assistant-provider');
      expect(find.text('OpenAI 兼容接口'), findsOneWidget);
      for (final id in [
        'deepseek',
        'moonshot',
        'glm',
        'qwen',
        'gemini',
        'custom',
      ]) {
        expect(by('provider-$id'), findsOneWidget);
      }
      expect(by('provider-openai'), findsNothing);
      expect(find.text('Google'), findsNothing);
      await hit(t, 'provider-deepseek');
      await hit(t, 'assistant-key');
      await t.enterText(by('service-input-token'), 'demo-draft-only');
      expect(requests, isEmpty);
      await hit(t, 'fetch-service-models');
      expect(written, isEmpty);
      expect(service.prefs['respondOnline'], isNot(true));
      await t.enterText(by('model-filter'), 'PREM');
      await t.pumpAndSettle();
      expect(find.text('trial-free'), findsNothing);
      await t.tap(find.text('trial-premium'));
      await t.pumpAndSettle();
      expect(service.model, 'deepseek-flash');
      await hit(t, 'test-service');
      expect(service.model, 'trial-premium');
      expect(requests.single.toString(), 'https://api.deepseek.com/models');
      expect(written, [service.scope]);
      expect(jsonEncode(service.prefs), isNot(contains('demo-draft-only')));
      expect(service.prefs['respondOnline'], isTrue);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'a missing catalog preserves a legacy alias and allows an offline manual save',
    (t) async {
      var calls = 0;
      final ops = await start(
        t,
        stored: true,
        transport: (uri, headers, body) async {
          calls++;
          expect(uri.toString(), 'https://mock.example/v1/models');
          return {'data': []};
        },
      );
      final dynamic host = t.state(find.byType(Overview));
      final service = host.online as OnlineServices;
      service.setAllowed(Online.chat, true);
      service.prefs.addAll({
        'provider': 'custom',
        'customName': '我的服务',
        'customRoot': 'https://mock.example/v1',
        'model.custom': 'previous-id',
      });
      await go(t, '助手设置');
      expect(find.text('我的服务'), findsOneWidget);
      await hit(t, 'assistant-key');
      await hit(t, 'fetch-service-models');
      expect(find.textContaining('可手动填写模型 ID'), findsOneWidget);
      expect(service.model, 'previous-id');
      await t.enterText(by('service-input-model'), 'manual-id');
      await hit(t, 'save-service-offline');
      expect(service.model, 'manual-id');
      expect(service.title, '我的服务');
      expect(service.prefs['respondOnline'], isFalse);
      expect(calls, 1);
      expect(ops, isNot(contains('write')));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('saved key is not read by toggling online answers', (t) async {
    final ops = await start(t, stored: true, compact: true);
    final dynamic owner = t.state(find.byType(Overview));
    await go(t, '助手设置');
    await hit(t, 'assistant-online');
    expect(find.text('允许'), findsOneWidget);
    await back(t);
    expect(owner.online.enabled(Online.chat), isFalse);
    expect(owner.prefs['respondOnline'], isNot(true));
    await hit(t, 'assistant-online');
    await t.tap(find.text('允许'));
    await t.pumpAndSettle();
    expect(owner.online.enabled(Online.chat), isTrue);
    expect(owner.prefs['respondOnline'], isTrue);
    await hit(t, 'assistant-online');
    expect(owner.prefs['respondOnline'], isFalse);
    expect(ops, isNot(contains('read')));
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'model selection and server changes never carry draft keys across endpoints',
    (t) async {
      final ops = await start(t, compact: true);
      String value(String id) => t.widget<TextField>(by(id)).controller!.text;
      await go(t, '助手设置');
      expect(find.text('DeepSeek'), findsOneWidget);
      await hit(t, 'assistant-provider');
      await hit(t, 'provider-gemini');
      await hit(t, 'assistant-model');
      await hit(t, 'mode-hydrogen');
      expect(find.text('Gemini 4 Hydrogen'), findsOneWidget);
      await hit(t, 'assistant-provider');
      await hit(t, 'provider-deepseek');
      await hit(t, 'assistant-model');
      expect(by('mode-think'), findsNothing);
      await hit(t, 'mode-v4');
      expect(find.text('DeepSeek Pro'), findsOneWidget);
      await hit(t, 'assistant-provider');
      await hit(t, 'provider-custom');
      await hit(t, 'assistant-model');
      expect(value('custom-model-id'), isEmpty);
      await t.enterText(by('custom-model-id'), 'demo/custom');
      await hit(t, 'custom-model-save');
      expect(find.text('demo/custom'), findsOneWidget);
      await hit(t, 'assistant-key');
      const input = 'service-input-token';
      await t.enterText(by(input), 'placeholder');
      expect(t.widget<TextField>(by(input)).obscureText, isTrue);
      for (final id in ['qwen', 'glm', 'moonshot', 'deepseek', 'gemini']) {
        expect(by('preset-$id'), findsNothing);
      }
      for (final id in ['silicon', 'doubao', 'openai', 'router', 'custom']) {
        expect(by('preset-$id'), findsOneWidget);
      }
      await hit(t, 'preset-router');
      expect(value(input), isEmpty);
      expect(value('service-input-alias'), 'OpenRouter');
      expect(value('service-input-model'), 'openai/gpt-4o-mini');
      await hit(t, 'test-service');
      expect(find.text('请填写有效的 API Key'), findsOneWidget);
      expect(ops, everyElement('exists'));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'an accidentally pasted key is neither previewed nor kept in offline chat',
    (t) async {
      final ops = await start(t);
      await go(t, '问助手');
      const draft = '帮我看 sk-demo-dummy-only-not-real';
      await t.enterText(by('assistant-query'), draft);
      await hit(t, 'chat-send');
      expect(find.textContaining('提问中可能含有密钥'), findsOneWidget);
      expect(by('chat-preview-question'), findsNothing);
      await back(t);
      await go(t, '问助手');
      expect(find.textContaining(draft), findsNothing);
      expect(ops, everyElement('exists'));
    },
  );

  testWidgets(
    'local assistant shows source rows and removes retained conversations',
    (t) async {
      final ops = await start(t);
      await go(t, '问助手');
      await hit(t, 'chat-prompt-0');
      final summary = find.textContaining('13,089.26');
      expect(summary, findsOneWidget);
      await t.tap(summary);
      await t.pumpAndSettle();
      expect(find.text('相关流水'), findsOneWidget);
      await back(t);
      await hit(t, 'chat-settings');
      await hit(t, 'assistant-keep');
      await t.tap(find.text('清空').last);
      await t.pumpAndSettle();
      await back(t);
      expect(summary, findsNothing);
      await hit(t, 'chat-prompt-0');
      expect(summary, findsOneWidget);
      await back(t);
      await go(t, '问助手');
      expect(summary, findsNothing);
      expect(ops, everyElement('exists'));
    },
  );

  SendJson planner(List<Json> calls, {String? first, List<String>? plans}) =>
      (uri, headers, body) async {
        final user = jsonDecode(
          (body!['messages'] as List).last['content'] as String,
        ) as Json;
        calls.add(user);
        final content = user.length == 1
            ? plans?.removeAt(0) ??
                  first ??
                  jsonEncode({
                    'period': {'start': '2026-12-01', 'end': '2026-12-25'},
                    'fields': ['summary', 'categories', 'details', 'memory'],
                  })
            : '精选范围已汇总';
        return {
          'choices': [
            {
              'message': {'content': content},
            },
          ],
        };
      };

  Future<void> enterOnline(
    WidgetTester t,
    List<Json> calls, {
    String? first,
    bool memory = false,
    List<String>? plans,
  }) async {
    await start(
      t,
      stored: true,
      transport: planner(calls, first: first, plans: plans),
    );
    await go(t, '联网');
    await hit(t, 'net-chat');
    await back(t);
    await go(t, '助手设置');
    await hit(t, 'assistant-online');
    await back(t);
    final dynamic owner = t.state(find.byType(Overview));
    if (memory) {
      final book = owner.book as LedgerBook;
      book.options['questions'] = <Json>[
        for (final online in [false, true])
          {
            'ask': '之前的追问',
            'day': '2026-12-29',
            'time': '10:00',
            'count': 0,
            'action': '',
            'reply': online ? '在线摘要' : '本地私密对话',
            'source': online ? '在线' : '本机',
            'conversation': 'saved',
            if (online) 'audience': conversationScope(owner.online),
          },
      ];
    }
    await go(t, '问助手');
  }

  testWidgets(
    'first-class providers use their own endpoint and keep each saved model',
    (t) async {
      await start(t, compact: true);
      final dynamic host = t.state(find.byType(Overview));
      await go(t, '助手设置');
      final online = host.online as OnlineServices;
      for (final p in {
        'moonshot': 'kimi-k3.1-pro',
        'glm': 'glm-5.3-flash',
        'qwen': 'qwen-plus',
        'deepseek': 'deepseek-flash',
      }.entries) {
        await hit(t, 'assistant-provider');
        await hit(t, 'provider-${p.key}');
        expect(online.root, providers[p.key]!.root);
        expect(online.model, p.value);
        expect(online.canPropose, isFalse);
        expect(host.prefs['respondOnline'], isNot(true));
        expect(t.takeException(), isNull);
      }
    },
  );

  Future<void> askAgent(WidgetTester t, String q) async {
    await t.enterText(by('assistant-query'), q);
    await hit(t, 'chat-send');
    expect(t.takeException(), isNull);
  }

  testWidgets(
    'month grant covers 25th and 26th without history, extra fields still ask',
    (t) async {
      final calls = <Json>[];
      await enterOnline(
        t,
        calls,
        plans: [
          '{"fields":["summary"],"period":"this_month"}',
          '{"fields":["summary","categories","memory"],"period":"this_month"}',
          '{"answer":"请先授权对话记录"}',
          '{"fields":["details","memory"],"period":"this_month"}',
        ],
      );
      await askAgent(t, '本月支出多少');
      expect(find.text('整个账本'), findsOneWidget);
      expect(find.text('允许读取整个账本'), findsOneWidget);
      await hit(t, 'share-scope');
      await hit(t, 'preview-send');
      for (final d in [25, 26]) {
        await askAgent(t, '那 $d 号呢？');
        expect(by('preview-send'), findsNothing);
        expect(calls.last['期间'], '2026-12-$d – 2026-12-$d');
        expect(calls.last.containsKey('此前在线问答'), isFalse);
      }
      await askAgent(t, '那天的明细');
      expect(by('preview-details'), findsOneWidget);
      expect(calls.last.keys, ['问题']);
      await hit(t, 'preview-local');
    },
  );

  testWidgets(
    'polite deletion stays on the selected breakfast through repeats and confirmation',
    (t) async {
      final calls = <Json>[];
      await enterOnline(
        t,
        calls,
        plans: ['{"fields":["details"],"period":"yesterday"}'],
      );
      final dynamic host = t.state(find.byType(Overview, skipOffstage: false));
      final ledger = host.book as LedgerBook;
      final service = host.online as OnlineServices;
      service.prefs['chat.review'] = service.assistant.consent;
      late Entry target;
      host.change(() {
        target = ledger.add(
          Entry(
            -1,
            '07:02',
            '早餐',
            1350,
            Kind.food,
            account: ledger.usable.firstWhere((c) => c.unit == 'CNY').id,
          ),
        );
      });
      await t.pumpAndSettle();
      final before = ledger.records.length;
      await askAgent(t, '昨天都买了什么');
      await hit(t, 'preview-send');
      expect(calls.last.values.whereType<List>().single.length, greaterThan(1));
      for (final q in ['那你可以帮我删掉早餐吗', '你可以帮我删掉吗', '你帮我删一下，谢谢']) {
        await askAgent(t, q);
        expect(by('chat-review'), findsOneWidget, reason: q);
        expect(find.textContaining('点开原记录'), findsNothing);
        expect(ledger.records, hasLength(before));
        expect(calls, hasLength(2));
      }
      await hit(t, 'chat-review');
      expect(find.textContaining('07:02'), findsOneWidget);
      expect(ledger.records[target.id], same(target));
      await hit(t, 'chat-confirm-delete');
      expect(ledger.records[target.id], isNull);
      expect(ledger.records, hasLength(before - 1));
      await t.tap(find.text('撤销').last);
      await t.pumpAndSettle();
      expect(ledger.records[target.id]?.raw, 1350);
      await hit(t, 'chat-new');
      await askAgent(t, '你帮我删一下，谢谢');
      expect(by('chat-review'), findsNothing);
      expect(find.textContaining('要删哪一笔'), findsOneWidget);
      expect(calls, hasLength(2));
    },
  );

  testWidgets(
    'read only offers permissions in place and restores the prompt without sending',
    (t) async {
      final calls = <Json>[];
      await enterOnline(
        t,
        calls,
        plans: ['{"fields":["details"],"period":"yesterday"}'],
      );
      await askAgent(t, '昨天午餐吃了啥');
      await hit(t, 'preview-send');
      const edit = '把这笔改成18元';
      await askAgent(t, edit);
      expect(by('chat-review'), findsNothing);
      expect(by('chat-change-access'), findsOneWidget);
      await hit(t, 'chat-change-access');
      await back(t);
      expect(by('chat-change-access'), findsOneWidget);
      await hit(t, 'chat-change-access');
      await t.tap(find.text('修改需批准').last);
      await t.pumpAndSettle();
      expect(by('chat-change-access'), findsNothing);
      expect(t.widget<TextField>(by('assistant-query')).controller!.text, edit);
      expect(calls, hasLength(2));
      await hit(t, 'chat-send');
      expect(by('chat-review'), findsOneWidget);
      expect(find.textContaining('18.00'), findsOneWidget);
      expect(calls, hasLength(2));
      await hit(t, 'chat-access');
      await t.tap(find.text('只读').last);
      await t.pumpAndSettle();
      expect(by('chat-review'), findsNothing);
    },
  );

  testWidgets(
    'breakfast follow-ups retain the approved day without resending the conversation',
    (t) async {
      final calls = <Json>[];
      await enterOnline(
        t,
        calls,
        plans: [
          '{"period":"yesterday","fields":["details"]}',
          '{"period":"today","fields":["details","memory"]}',
          '{"answer":"没有记录"}',
          '{"answer":"不知道"}',
        ],
      );
      final dynamic host = t.state(find.byType(Overview, skipOffstage: false));
      final book = host.book as LedgerBook;
      host.change(() {
        book.add(
          Entry(
            -1,
            '07:01',
            '早餐',
            1350,
            Kind.food,
            note: '煎蛋',
            account: book.usable.firstWhere((a) => a.unit == 'CNY').id,
          ),
        );
      });
      await t.pumpAndSettle();
      await askAgent(t, '昨天买了啥');
      await hit(t, 'share-scope');
      await hit(t, 'preview-send');
      final initial = calls[1];
      expect(initial.values.whereType<List>().single.join(), contains('早餐'));
      for (final q in ['早餐吃了啥', '几点', '昨天早餐吃了啥']) {
        final before = calls.length;
        await askAgent(t, q);
        expect(calls[before], {'问题': q});
        expect(by('preview-send'), findsNothing, reason: q);
        expect(calls, hasLength(before + 2), reason: q);
        final follow = calls.last;
        expect(follow['期间'], initial['期间']);
        final rows = follow.values.whereType<List>().single;
        expect(rows, isNotEmpty);
        expect(rows, everyElement(contains('早餐')));
      }
    },
  );

  testWidgets(
    'conversation access expires in new chat and one-time access does not carry over',
    (t) async {
      final calls = <Json>[];
      await enterOnline(
        t,
        calls,
        plans: [
          '{"period":"yesterday","fields":["summary"]}',
          '{"period":"this_month","fields":["categories"]}',
          '{"period":"this_month","fields":["categories"]}',
          '{"period":"this_month","fields":["categories"]}',
        ],
      );
      await askAgent(t, '昨天花了多少');
      expect(find.text('允许读取整个账本'), findsOneWidget);
      await hit(t, 'preview-send');
      await askAgent(t, '本月分类排行');
      expect(calls, hasLength(4));
      expect(by('preview-send'), findsNothing);
      await hit(t, 'chat-new');
      await askAgent(t, '本月分类排行');
      expect(by('preview-send'), findsOneWidget);
      await hit(t, 'share-session');
      await hit(t, 'preview-send');
      await askAgent(t, '本月分类排行');
      expect(by('preview-send'), findsOneWidget);
      expect(calls, hasLength(7));
      await hit(t, 'preview-local');
    },
  );

  testWidgets('always read is optional and independent of write access', (
    t,
  ) async {
    final calls = <Json>[];
    await enterOnline(
      t,
      calls,
      first: '{"period":"this_month","fields":["summary"]}',
    );
    await hit(t, 'chat-settings');
    await hit(t, 'assistant-always-read');
    await t.tap(find.text('允许').last);
    await t.pumpAndSettle();
    await back(t);
    await askAgent(t, '本月花了多少');
    expect(by('preview-send'), findsNothing);
    expect(calls, hasLength(2));
    await hit(t, 'chat-new');
    await askAgent(t, '本月花了多少');
    expect(calls, hasLength(4));
    await askAgent(t, '删除昨天早餐');
    expect(calls, hasLength(4));
    await hit(t, 'chat-settings');
    await hit(t, 'assistant-always-read');
    await back(t);
    await askAgent(t, '本月花了多少');
    expect(by('preview-send'), findsOneWidget);
    await hit(t, 'preview-local');
  });

  testWidgets(
    'similar assistant matches include time and payer and disappear immediately on hide',
    (t) async {
      final calls = <Json>[];
      await enterOnline(
        t,
        calls,
        first: '{"tool":"prepare","op":"edit","match":"同名付款","period":"today","amount":"18.00"}',
      );
      final dynamic host = t.state(find.byType(Overview, skipOffstage: false));
      final ledger = host.book as LedgerBook;
      final service = host.online as OnlineServices;
      service.prefs['chat.review'] = service.assistant.consent;
      final cards = ledger.usable
          .where((c) => c.unit == 'CNY')
          .take(2)
          .toList();
      host.change(() {
        for (var i = 0; i < 2; i++) {
          ledger.add(
            Entry(
              0,
              i == 0 ? '08:15' : '15:29',
              '同名付款',
              2340,
              Kind.food,
              account: cards[i].id,
            ),
          );
        }
      });
      await t.pumpAndSettle();
      await askAgent(t, '把今天同名付款改成18元');
      await hit(t, 'chat-review');
      expect(
        find.textContaining('08:15 · ${cards.first.name}'),
        findsOneWidget,
      );
      expect(find.textContaining('15:29 · ${cards.last.name}'), findsOneWidget);
      host.change(() => host.hidden = true);
      await t.pump();
      expect(find.textContaining('23.40'), findsNothing);
      expect(find.textContaining('同名付款'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'agent chart and help need no ledger upload, proposal opens the standard editor only after a tap',
    (t) async {
      final calls = <Json>[];
      await enterOnline(
        t,
        calls,
        plans: [
          '{"tool":"chart","kind":"pie","period":"this_month"}',
          '{"tool":"help","topic":"widgets"}',
          '{"tool":"prepare","op":"add","title":"研讨会茶点","amount":"16.50","flow":"expense","category":"餐饮"}',
          '{"tool":"prepare","op":"edit","match":"研讨会茶点","period":"today","amount":"19.20","excludeBudget":true}',
        ],
      );
      final dynamic host = t.state(find.byType(Overview, skipOffstage: false));
      final ledger = host.book as LedgerBook;
      final original = ledger.records.length;
      await askAgent(t, '把本月支出画成饼图');
      expect(by('chat-plot-pie'), findsOneWidget);
      await askAgent(t, '小组件在哪里？');
      expect(find.textContaining('长按手机桌面'), findsOneWidget);
      await askAgent(t, '记一笔研讨会茶点16.50元');
      expect(by('chat-review'), findsNothing);
      expect(calls, hasLength(2));
      expect(ledger.records, hasLength(original));
      await hit(t, 'chat-settings');
      await hit(t, 'assistant-permission');
      await t.tap(find.text('修改需批准').last);
      await t.pumpAndSettle();
      await back(t);
      expect(host.online.canPropose, isTrue);
      await askAgent(t, '记一笔研讨会茶点16.50元，餐饮');
      expect(by('chat-review'), findsOneWidget);
      expect(ledger.records, hasLength(original));
      await hit(t, 'chat-review');
      expect(by('key-再记'), findsNothing);
      expect(ledger.records, hasLength(original));
      await hit(t, 'key-完成');
      expect(ledger.records, hasLength(original + 1));
      expect(by('chat-review'), findsNothing);
      final saved = ledger.records.values.singleWhere(
        (e) => e.title == '研讨会茶点',
      );
      expect(saved.raw, 1650);
      await askAgent(t, '把今天研讨会茶点改成19.20元，不计入预算');
      await hit(t, 'chat-review');
      expect(ledger.records[saved.id]?.raw, 1650);
      await back(t);
      expect(ledger.records[saved.id]?.raw, 1650);
      await hit(t, 'chat-review');
      await hit(t, 'key-完成');
      expect(ledger.records, hasLength(original + 1));
      final after = ledger.records.values.singleWhere(
        (e) => e.title == '研讨会茶点',
      );
      expect((after.raw, after.excludeBudget), (1920, true));
      expect(calls, hasLength(4));
      expect(calls.every((q) => q.keys.single == '问题'), isTrue);
      expect(by('chat-review'), findsNothing);
      await t.tap(find.text('撤销').last);
      await t.pumpAndSettle();
      final prior = ledger.records.values.singleWhere(
        (e) => e.title == '研讨会茶点',
      );
      expect((prior.raw, prior.excludeBudget), (1650, false));
      expect(find.text('已撤销修改'), findsOneWidget);
      final row = (ledger.options['questions'] as List).last as Json;
      expect(row['count'], 0);
      expect(row.containsKey('evidence'), isFalse);
    },
  );

  testWidgets(
    'undoing an assistant addition synchronizes the receipt and removes the evidence',
    (t) async {
      final calls = <Json>[];
      await enterOnline(
        t,
        calls,
        first: '{"tool":"prepare","op":"add","title":"便利店买水","amount":"3.50","flow":"expense"}',
      );
      final dynamic host = t.state(find.byType(Overview, skipOffstage: false));
      final ledger = host.book as LedgerBook;
      final service = host.online as OnlineServices;
      service.prefs['chat.review'] = service.assistant.consent;
      final before = ledger.records.length;
      await askAgent(t, '记一笔便利店买水3.50元');
      await hit(t, 'chat-review');
      await hit(t, 'key-完成');
      expect(ledger.records, hasLength(before + 1));
      await t.tap(find.text('撤销').last);
      await t.pumpAndSettle();
      expect(ledger.records, hasLength(before));
      expect(find.text('已撤销新增'), findsOneWidget);
      expect(by('chat-review'), findsNothing);
    },
  );
  testWidgets(
    'local charts fit large text and an unsupported question can be carried over without sending',
    (t) async {
      await start(t, compact: true, stored: true);
      final dynamic host = t.state(find.byType(Overview));
      host.online.setAllowed(Online.chat, true);
      host.prefs['model.deepseek'] = 'deepseek-flash';
      await go(t, '问助手');
      for (final c in {
        '饼图': 'pie',
        '折线图': 'line',
        '柱状图': 'bar',
        '直方图': 'histogram',
      }.entries) {
        await askAgent(t, '本月支出${c.key}');
        final plot = by('chat-plot-${c.value}');
        expect(plot, findsOneWidget);
        await t.ensureVisible(plot);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      }
      const prompt = '帮忙解释一下机会成本';
      await askAgent(t, prompt);
      await hit(t, 'chat-try-online');
      expect(
        t.widget<TextField>(by('assistant-query')).controller!.text,
        prompt,
      );
      expect(by('chat-review'), findsNothing);
      expect(by('chat-preview-question'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'chat header keeps the online geometry before and after the first message',
    (t) async {
      final sent = <Json>[];
      await enterOnline(t, sent, first: '{"answer":"收到"}');
      Future<void> mode(String name) async {
        await t.tap(
          find.descendant(of: by('chat-mode'), matching: find.text(name)),
        );
        await t.pump();
      }

      const pinned = ['chat-back', 'chat-mode', 'chat-settings', 'chat-new'];
      Map<String, Rect> geometry() => {
        for (final k in pinned) k: t.getRect(by(k)),
      };
      final empty = geometry();
      final access = t.getRect(by('chat-access'));
      await askAgent(t, '你好');
      expect(geometry(), empty);
      expect(t.getRect(by('chat-access')), access);
      await mode('本机');
      await t.pumpAndSettle();
      expect(geometry(), empty);
      await askAgent(t, '余额多少');
      expect(geometry(), empty);
      for (final width in [320.0, 360.0, 1280 / 3.25, 600.0]) {
        t.view.physicalSize = Size(width, 812) * t.view.devicePixelRatio;
        await t.pumpAndSettle();
        final local = geometry();
        final history = t.getRect(by('chat-history'));
        await mode('在线');
        for (final ms in [12, 105, 160]) {
          await t.pump(Duration(milliseconds: ms));
          expect(geometry(), local, reason: '$width / $ms');
        }
        await t.pumpAndSettle();
        final ordered = [
          for (final key in [
            'chat-back',
            'chat-mode',
            'chat-access',
            'chat-history',
            'chat-settings',
            'chat-new',
          ])
            t.getRect(by(key)),
        ];
        expect(ordered[3], history);
        for (var i = 1; i < ordered.length; i++) {
          expect(
            ordered[i].left,
            greaterThanOrEqualTo(ordered[i - 1].right - .01),
          );
          expect(ordered[i].center.dy, closeTo(ordered[0].center.dy, .1));
        }
        expect(ordered[1].width, greaterThanOrEqualTo(104));
        expect(ordered.last.right, lessThanOrEqualTo(width));
        await mode('本机');
        await t.pumpAndSettle();
        expect(geometry(), local);
        expect(t.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'switching modes partitions transcripts, drafts and local history',
    (t) async {
      final sent = <Json>[];
      await enterOnline(t, sent, memory: true, first: '{"answer":"本次在线答复"}');
      final dynamic host = t.state(find.byType(Overview, skipOffstage: false));
      final book = host.book as LedgerBook;
      final query = by('assistant-query');
      String draft() => t.widget<TextField>(query).controller!.text;
      Future<void> switchTo(String name) async {
        await t.tap(
          find.descendant(of: by('chat-mode'), matching: find.text(name)),
        );
        await t.pump();
        if (name == '本机') {
          expect(find.text('本次在线答复', findRichText: true), findsNothing);
        }
        await t.pumpAndSettle();
      }

      expect(find.text('本地私密对话'), findsNothing);
      await t.enterText(query, '在线专属问题');
      await hit(t, 'chat-send');
      final button = t.getCenter(by('chat-new'));
      await t.enterText(query, '未发送的在线草稿');
      await switchTo('本机');
      expect(draft(), isEmpty);
      expect(find.text('在线专属问题'), findsNothing);
      expect(find.text('本地私密对话'), findsNothing);
      expect(t.getCenter(by('chat-new')), button);
      await t.enterText(query, '本机一：今天花了多少');
      await hit(t, 'chat-send');
      await t.enterText(query, '本机二：余额多少');
      await hit(t, 'chat-send');
      expect(find.text('本机一：今天花了多少'), findsNothing);
      expect(find.text('本机二：余额多少'), findsOneWidget);
      await hit(t, 'chat-history');
      expect(find.text('本机一：今天花了多少'), findsOneWidget);
      expect(find.text('在线专属问题'), findsNothing);
      await back(t);
      await t.enterText(query, '不会交给模型的草稿');
      await switchTo('在线');
      expect(draft(), '未发送的在线草稿');
      expect(find.text('在线专属问题'), findsOneWidget);
      expect(find.text('本机二：余额多少'), findsNothing);
      await switchTo('本机');
      expect(draft(), isEmpty);
      expect(find.text('本机二：余额多少'), findsNothing);
      await hit(t, 'chat-history');
      await t.tap(find.text('清空对话'));
      await t.pumpAndSettle();
      await t.tap(find.text('清空').last);
      await t.pumpAndSettle();
      expect(by('chat-history'), findsNothing);
      expect(book.options['questions'], hasLength(2));
      await switchTo('在线');
      expect(find.text('在线专属问题'), findsOneWidget);
      expect(sent, [
        {'问题': '在线专属问题'},
      ]);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'a late service response cannot replace a new local request or revive on return',
    (t) async {
      final gate = Completer<Json>();
      var calls = 0;
      await start(
        t,
        stored: true,
        transport: (uri, h, b) async {
          calls++;
          return gate.future;
        },
      );
      final dynamic owner = t.state(find.byType(Overview));
      final online = owner.online as OnlineServices;
      online.setAllowed(Online.chat, true);
      online.prefs.addAll({
        'model.deepseek': 'deepseek-flash',
        'respondOnline': true,
      });
      await go(t, '问助手');
      await t.enterText(by('assistant-query'), '稍后返回的在线问题');
      await t.tap(by('chat-send'));
      await t.pump();
      expect(calls, 1);
      await t.tap(find.text('本机'));
      await t.pump();
      expect(find.text('稍后返回的在线问题'), findsNothing);
      await t.tap(by('chat-prompt-0'));
      await t.pump(const Duration(milliseconds: 40));
      gate.complete({
        'choices': [
          {
            'message': {'content': '{"answer":"过期回答"}'},
          },
        ],
      });
      await t.pump();
      expect(find.text('过期回答', findRichText: true), findsNothing);
      await t.pumpAndSettle();
      expect(find.textContaining('13,089.26'), findsOneWidget);
      expect(
        (owner.book.options['questions'] as List).single['online'],
        isFalse,
      );
      await t.tap(find.text('在线'));
      await t.pumpAndSettle();
      expect(by('chat-history'), findsNothing);
      expect(find.text('过期回答', findRichText: true), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'returning to the same online thread requires a fresh ledger grant',
    (t) async {
      final sent = <Json>[];
      await enterOnline(
        t,
        sent,
        first: '{"period":"this_month","fields":["summary"]}',
      );
      await hit(t, 'chat-prompt-0');
      await hit(t, 'preview-send');
      await t.tap(find.text('本机'));
      await t.pumpAndSettle();
      await t.tap(find.text('在线'));
      await t.pumpAndSettle();
      await hit(t, 'chat-prompt-0');
      expect(sent, hasLength(3));
      expect(by('preview-send'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'suggestions remain clipped to the composer margins during a drag',
    (t) async {
      await start(t, compact: true);
      await go(t, '问助手');
      final bounds = t.getRect(by('chat-prompt-viewport'));
      expect(bounds.left, 16);
      expect(bounds.right, t.getRect(by('chat-send')).right);
      expect(t.getRect(by('chat-prompt-0')).left, bounds.left);
      final drag = await t.startGesture(bounds.center);
      await drag.moveBy(const Offset(-35, 0));
      await t.pump();
      await drag.moveBy(const Offset(-50, 0));
      await t.pump(const Duration(milliseconds: 16));
      expect(t.getRect(by('chat-prompt-0')).left, lessThan(bounds.left));
      expect(t.getRect(by('chat-prompt-viewport')), bounds);
      await drag.up();
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );

  test(
    'legacy mixed history keeps online turns even after 100 local questions',
    () {
      final archive = ChatArchive([
        {'ask': '私人话题', 'reply': '在本机', 'source': '本机', 'conversation': 'a'},
        {
          'ask': '公开问题',
          'reply': '可共享',
          'source': '在线',
          'conversation': 'a',
          'audience': 'target',
        },
        {
          'ask': '回退',
          'reply': '本机答复',
          'source': '本机',
          'online': true,
          'conversation': 'a',
        },
      ]);
      expect(archive.inMode(false).single['ask'], '私人话题');
      expect(
        conversationTurns(archive.inMode(true), 'a', 'target').single,
        contains('可共享'),
      );
      for (var i = 0; i < 100; i++) {
        archive.add({'ask': '本机$i', 'online': false, 'conversation': '$i'});
      }
      expect(archive.inMode(false), hasLength(100));
      expect(archive.inMode(true), hasLength(2));
      final reopened = ChatArchive(archive.snapshot());
      expect(reopened.inMode(true).last['ask'], '回退');
      expect(reopened.inMode(false).first['ask'], '本机0');
    },
  );

  testWidgets(
    'the current conversation can reuse a narrow grant, a new chat cannot',
    (t) async {
      final sent = <Json>[];
      await enterOnline(
        t,
        sent,
        first: '{"period":"this_month","fields":["summary"]}',
      );
      await hit(t, 'chat-effort');
      await t.tap(find.text('高').last);
      await t.pumpAndSettle();
      expect(find.text('思考 · 高'), findsOneWidget);
      await hit(t, 'chat-prompt-0');
      await hit(t, 'share-scope');
      await hit(t, 'preview-send');
      await t.enterText(by('assistant-query'), '本月剩多少');
      await hit(t, 'chat-send');
      expect(sent, hasLength(4));
      expect(by('preview-send'), findsNothing);
      expect(
        t.getCenter(by('chat-new')).dy,
        closeTo(t.getCenter(by('chat-mode')).dy, 2),
      );
      expect(
        t.getCenter(by('chat-new')).dx,
        greaterThan(t.getCenter(by('chat-settings')).dx),
      );
      await hit(t, 'chat-new');
      await hit(t, 'chat-prompt-0');
      expect(by('preview-send'), findsOneWidget);
      await hit(t, 'share-session');
      await hit(t, 'preview-send');
      await t.enterText(by('assistant-query'), '本月剩多少');
      await hit(t, 'chat-send');
      expect(by('preview-send'), findsOneWidget);
      expect(sent, hasLength(7));
    },
  );

  testWidgets(
    'preview count controls the actual payload and changing subject asks again',
    (t) async {
      final sent = <Json>[];
      await enterOnline(
        t,
        sent,
        first: '{"period":"this_month","fields":["details"]}',
      );
      await t.enterText(by('assistant-query'), '本月收支明细');
      await hit(t, 'chat-send');
      expect(sent, hasLength(1));
      expect(by('detail-limit'), findsOneWidget);
      await t.ensureVisible(find.text('100 笔').last);
      await t.pumpAndSettle();
      await t.tap(find.text('100 笔').last);
      await t.pumpAndSettle();
      await hit(t, 'share-scope');
      await hit(t, 'preview-send');
      expect(sent[1].values.whereType<List>().single, hasLength(100));
      await t.enterText(by('assistant-query'), '本月牛肉面明细');
      await hit(t, 'chat-send');
      expect(by('preview-send'), findsOneWidget);
      expect(sent, hasLength(3));
      await hit(t, 'preview-send');
      final rows = sent[3].values.whereType<List>().single;
      expect(rows, isNotEmpty);
      expect(rows, everyElement(contains('牛肉面')));
    },
  );

  testWidgets(
    'Markdown answers never contact external images or ask for access',
    (t) async {
      final sent = <Json>[];
      await enterOnline(
        t,
        sent,
        first: jsonEncode({
          'answer': '## 预算\n\n- **餐饮**\n- 交通\n\n|日期|金额|\n|---|---|\n|周三|23|\n\n![插图](https://example.invalid/forbidden)',
        }),
      );
      await hit(t, 'chat-prompt-0');
      expect(sent.single.keys, ['问题']);
      expect(find.text('预算'), findsOneWidget);
      expect(find.text('餐饮', findRichText: true), findsOneWidget);
      expect(find.text('周三'), findsOneWidget);
      expect(find.textContaining('example.invalid'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'the planner sees only the question, then only the approved fields and dates',
    (t) async {
      final sent = <Json>[];
      await enterOnline(t, sent, memory: true);
      await t.enterText(by('assistant-query'), '看看本月的分类');
      await hit(t, 'chat-send');
      expect(sent.single, {'问题': '看看本月的分类'});
      expect(by('preview-memory'), findsOneWidget);
      expect(find.textContaining('答 · 在线摘要'), findsNothing);
      await hit(t, 'preview-memory');
      expect(find.textContaining('答 · 在线摘要'), findsOneWidget);
      expect(find.textContaining('答 · 本地私密对话'), findsNothing);
      await hit(t, 'preview-memory');
      await hit(t, 'share-memory');
      await hit(t, 'share-details');
      await hit(t, 'share-summary');
      await hit(t, 'preview-period');
      await t.enterText(by('exact-first'), '2026-12-20');
      await t.tap(find.text('应用').last);
      await t.pumpAndSettle();
      expect(sent.length, 1);
      await hit(t, 'preview-send');
      expect(sent.length, 2);
      expect(sent.last.keys, unorderedEquals(['问题', '期间', '分类支出']));
      expect(sent.last['期间'], '2026-12-20 – 2026-12-25');
      expect(find.text('精选范围已汇总'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'declining, dismissing and starting a fresh thread disclose no history or amounts',
    (t) async {
      final sent = <Json>[];
      await enterOnline(t, sent);
      await hit(t, 'chat-prompt-0');
      expect(by('preview-memory'), findsNothing);
      expect(by('preview-summary'), findsOneWidget);
      await hit(t, 'preview-local');
      expect(find.textContaining('13,089.26'), findsOneWidget);
      await t.enterText(by('assistant-query'), '预算如何');
      await hit(t, 'chat-send');
      await back(t);
      expect(
        t.widget<TextField>(by('assistant-query')).controller!.text,
        '预算如何',
      );
      expect(sent.length, 2);
      expect(sent.every((e) => e.keys.single == '问题'), isTrue);
      expect(t.takeException(), isNull);
    },
  );

  test(
    'discovery honors actual effort levels without guessing or exporting a key',
    () async {
      final prefs = <String, dynamic>{
        'provider': 'custom',
        'customRoot': 'https://models.example.org/v1',
        'model.custom': 'local-1',
      };
      final service = OnlineServices(
        prefs,
        token: (_) async => 'fake-key',
        transport: (u, h, b) async => {
          'data': [
            {
              'id': 'local-1',
              'effort': {
                'supported_levels': ['high', 'low', 'unknown', 'low'],
                'default_level': 'high',
              },
            },
            {'id': 'local-2'},
          ],
        },
      )..setAllowed(Online.chat, true);
      expect(service.thinkingParams, isEmpty);
      await service.models();
      expect(service.efforts, ['high', 'low']);
      expect(service.thinkingParams, {'reasoning_effort': 'low'});
      prefs[service.effortPreference] = 'high';
      expect(service.thinkingParams, {'reasoning_effort': 'high'});
      prefs['model.custom'] = 'local-2';
      expect(service.thinkingParams, isEmpty);
      prefs['model.custom'] = 'local-1';
      prefs['customRoot'] = 'https://elsewhere.example.org';
      expect(service.thinkingParams, isEmpty);
      expect(jsonEncode(prefs), isNot(contains('fake-key')));
    },
  );

  test(
    'scope parser separates budgets and rejects ambiguous extra requests',
    () {
      final b = LedgerBook.showcase();
      for (final bad in [
        '{"fields":["details","raw"],"period":"this_year"}',
        '{"fields":["summary"],"period":"all"}',
        '{"fields":["summary"],"period":{"start":"2026-12-09","end":"2026-12-03"}}',
        '{"fields":["summary"],"period":{"start":"2026-12-09","end":"2026-12-13","any":"yes"}}',
        '{"fields":["summary"],"period":"this_month","another":"yes"}',
      ]) {
        expect(() => ChatRequest.parse(bad, b), throwsA(isA<ServiceFailure>()));
      }
      final stats = SpendingIndex(b.all);
      Json request(String field) {
        final r = ChatRequest.parse(
          '{"fields":["$field"],"period":"this_month"}',
          b,
        );
        return r.sections(b, '本月', r.period, stats, []).values.single;
      }

      expect(request('summary').containsKey('预算'), false);
      expect(request('budget').containsKey('计入预算的支出'), true);
      expect(request('budget').containsKey('收入'), false);
    },
  );

  test(
    'details match before truncation and the model cannot expand the cap',
    () {
      final b = LedgerBook.blank();
      for (int i = 0; i < 126; i++) {
        b.postEntry(
          Entry(
            i == 0 ? -1 : 0,
            '11:05',
            i == 0 ? '肯德基' : '食堂',
            1200,
            Kind.food,
            account: '',
            categoryId: 'food',
          ),
        );
      }
      final index = SpendingIndex(b.all);
      const span = DaySpan(-2, 0);
      final d = ChatDetails.select(b, '肯德基消费', index, span);
      expect(d.count, 1);
      expect(d.rows.single, contains('肯德基'));
      expect(ChatDetails.select(b, '收支明细', index, span).rows, hasLength(25));
      expect(
        ChatDetails.select(b, '收支明细', index, span, limit: 100).rows,
        hasLength(100),
      );
      expect(
        ChatDetails.select(b, '收支明细', index, span, limit: 300).rows,
        hasLength(126),
      );
      expect(
        ChatDetails.select(b, '收支明细', index, span, limit: 999).rows,
        hasLength(25),
      );
    },
  );

  test(
    'speech uses only its scoped key and thinking profile and survives restart',
    () async {
      final prefs = <String, dynamic>{
        'provider': 'custom',
        'model.custom': 'qa-model',
        'customRoot': 'https://questions.example/v1',
        'respondOnline': false,
      };
      final configured = OnlineServices(prefs)..setAllowed(Online.chat, true);
      final speech = (
        providerId: 'deepseek',
        root: providers['deepseek']!.root,
        title: 'DeepSeek',
        model: 'deepseek-flash',
      );
      configured.selectVoice(speech);
      prefs['speechCleanup'] = configured.speechScope;
      final saved = jsonDecode(jsonEncode(prefs)) as Json;
      final seen = <String>[];
      final service = OnlineServices(
        saved,
        token: (scope) async {
          expect(scope, speech.scope);
          return 'voice-token';
        },
        transport: (uri, headers, data) async {
          expect(headers['Authorization'], 'Bearer voice-token');
          seen.add(uri.toString());
          if (data == null) {
            return {
              'data': [
                {'id': speech.model},
              ],
            };
          }
          expect(data['model'], speech.model);
          expect(data['thinking'], {'type': 'enabled'});
          expect(data['reasoning_effort'], 'low');
          expect(jsonDecode(data['messages'][1]['content']), {'转写': '咖啡九块'});
          return {
            'choices': [
              {
                'message': {'content': '咖啡9元'},
              },
            ],
          };
        },
      );
      saved['customRoot'] = 'https://elsewhere.example';
      expect(service.canCleanSpeech, isTrue);
      expect(await service.models(speech: true), [speech.model]);
      expect(await service.cleanSpeech('咖啡九块', permitted: () => true), '咖啡9元');
      expect(seen, [
        '${speech.root}/models',
        '${speech.root}/chat/completions',
      ]);
      service.setAllowed(Online.chat, false);
      service.setAllowed(Online.chat, true);
      expect(service.canCleanSpeech, isFalse);
      await expectLater(
        service.cleanSpeech('咖啡九块', permitted: () => true),
        rejects,
      );
    },
  );

  test('switching speech server during key lookup never sends a pending transcript', () async {
    final key = Completer<String>();
    var sent = false;
    final service = OnlineServices(
      {'provider': 'deepseek', 'model.deepseek': 'deepseek-v4-pro'},
      token: (_) => key.future,
      transport: (uri, headers, data) async {
        sent = true;
        return {};
      },
    )..setAllowed(Online.chat, true);
    service.selectVoice(null);
    service.prefs['speechCleanup'] = service.speechScope;
    final running = service.cleanSpeech('咖啡九块', permitted: () => true);
    service.selectVoice((
      providerId: 'custom',
      title: 'elsewhere',
      root: 'https://different.example/v1',
      model: 'voice',
    ));
    key.complete('dummy-before-switch');
    await expectLater(running, rejects);
    expect(sent, isFalse);
    expect(service.canCleanSpeech, isFalse);
  });
  test('separate voice and chat models keep independent thinking levels and consent', () async {
    final prefs = <String, dynamic>{
      'provider': 'deepseek',
      'model.deepseek': 'deepseek-v4-pro',
      'speechModel.deepseek': 'deepseek-flash',
      'respondOnline': true,
    };
    final sent = <Json>[];
    final s = OnlineServices(
      prefs,
      token: (_) async => 'fake-key',
      transport: (u, h, b) async {
        sent.add(b!);
        return {
          'choices': [
            {
              'message': {'content': '咖啡九块'},
            },
          ],
        };
      },
    )..setAllowed(Online.chat, true);
    prefs['speechCleanup'] = s.speechScope;
    prefs[s.effortPreference] = 'high';
    await s.cleanSpeech('咖啡九块', permitted: () => true);
    await s.answerOnline({'问题': '今天'});
    expect(sent.map((e) => e['model']), ['deepseek-flash', 'deepseek-v4-pro']);
    expect(sent.map((e) => e['reasoning_effort']), ['low', 'high']);
    prefs['speechModel.deepseek'] = 'other-model';
    expect(s.canCleanSpeech, isFalse);
  });
  test('speech is opt-in and sent alone to the selected destination', () async {
    final prefs = <String, dynamic>{
      'provider': 'deepseek',
      'model.deepseek': 'deepseek-flash',
      'respondOnline': true,
    };
    var sent = 0;
    final service = OnlineServices(
      prefs,
      token: (_) async => 'fake-key',
      transport: (u, h, b) async {
        sent++;
        expect(jsonDecode(b!['messages'][1]['content']), {'转写': '昨天那个咖啡九块九'});
        expect(b['reasoning_effort'], 'low');
        return {
          'choices': [
            {
              'message': {'content': '昨天咖啡九块九'},
            },
          ],
        };
      },
    )..setAllowed(Online.chat, true);
    Future<String> clean() =>
        service.cleanSpeech('昨天那个咖啡九块九', permitted: () => true);
    await expectLater(clean(), throwsA(isA<ServiceCancelled>()));
    prefs['speechCleanup'] = conversationScope(service);
    expect(await clean(), '昨天咖啡九块九');
    prefs['model.deepseek'] = 'deepseek-v4-pro';
    await expectLater(clean(), throwsA(isA<ServiceCancelled>()));
    expect(sent, 1);
  });

  testWidgets(
    'narrower follow-up is covered but more dates or fields require a new grant',
    (t) async {
      final sent = <Json>[];
      await enterOnline(
        t,
        sent,
        plans: [
          '{"period":"this_month","fields":["summary"]}',
          '{"period":"today","fields":["summary"]}',
          '{"period":"this_year","fields":["summary"]}',
          '{"period":"today","fields":["summary","details"]}',
        ],
      );
      Future<void> ask(String s) async {
        await t.enterText(by('assistant-query'), s);
        await hit(t, 'chat-send');
      }

      await ask('本月');
      await hit(t, 'share-scope');
      await hit(t, 'preview-send');
      await ask('只看今天');
      expect(sent, hasLength(4));
      await ask('今年');
      expect(sent, hasLength(5));
      expect(by('preview-send'), findsOneWidget);
      await hit(t, 'share-scope');
      await hit(t, 'preview-send');
      await ask('今天都买了什么');
      expect(sent, hasLength(7));
      expect(by('preview-details'), findsOneWidget);
      expect(sent.last.keys, ['问题']);
      await hit(t, 'preview-local');
      expect(sent, hasLength(7));
    },
  );

  testWidgets(
    'a settings question quotes the current manual in a single round trip',
    (t) async {
      final sent = <Json>[];
      await enterOnline(t, sent, first: '{"answer":"预算可以按周设置"}');
      await t.enterText(by('assistant-query'), '预算怎么设置');
      await hit(t, 'chat-send');
      expect(sent.single, {'问题': '预算怎么设置'});
      expect(find.text(ledgerHelp['budget']!.$2), findsOneWidget);
      expect(by('preview-send'), findsNothing);
    },
  );

  testWidgets('general non-product questions need one request and no access', (
    t,
  ) async {
    final sent = <Json>[];
    await enterOnline(t, sent, first: '{"answer":"也叫机会成本"}');
    await askAgent(t, '放弃的那个选择有什么成本');
    expect(sent.single, {'问题': '放弃的那个选择有什么成本'});
    expect(find.text('也叫机会成本'), findsOneWidget);
    expect(by('preview-send'), findsNothing);
  });

  testWidgets(
    'hiding balances hides prior questions and answers until explicitly restored',
    (t) async {
      final ops = await start(t);
      await go(t, '问助手');
      await t.enterText(by('assistant-query'), '支付宝余额多少');
      await hit(t, 'chat-send');
      final answer = find.textContaining('到下月底预计');
      expect(answer, findsOneWidget);
      await back(t);
      await go(t, '金额隐私');
      await go(t, '问助手');
      expect(answer, findsNothing);
      expect(find.textContaining('支付宝余额'), findsNothing);
      expect(by('assistant-query'), findsNothing);
      expect(by('chat-prompt-0'), findsNothing);
      expect(find.textContaining('金额已隐藏'), findsOneWidget);
      await back(t);
      await go(t, '金额隐私');
      await go(t, '问助手');
      expect(answer, findsOneWidget);
      expect(ops, everyElement('exists'));
    },
  );
}
