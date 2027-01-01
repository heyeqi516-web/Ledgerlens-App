import 'dart:convert';
import 'package:flutter/services.dart';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ledger/main.dart' show paymentWorker;
import 'recovery_test.dart' show isolated, personal;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final automatic in [false, true]) {
    test(
      'cold payment worker respects automatic=$automatic and commits before acknowledgement',
      () async {
        final dir = await isolated();
        final lib = await personal(dir, clock: DateTime.now);
        lib.book.options.addAll({
          'payment.scope': 'scope',
          'payment.grant': 'grant',
          'payment.wx': true,
          'payment.auto': automatic,
          'payment.wx.account': '',
        });
        expect(await lib.save(), isTrue);
        final notices = <Map>[];
        final consumed = <String>[];
        bool done = false;
        const bridge = MethodChannel('dev.sierror.ledger/background');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(bridge, (call) async {
          final args = call.arguments;
          switch (call.method) {
            case 'directory':
              return dir.path;
            case 'read':
              return {
                'configured': true,
                'granted': true,
                'rows': jsonEncode([
                  {
                    'id': '0123456789abcdef0123456789abcdef',
                    'source': 'wx',
                    'time': DateTime.now().millisecondsSinceEpoch,
                    'name': '早餐店',
                    'fen': 1230,
                    'strict': true,
                    'grant': 'grant',
                  },
                ]),
              };
            case 'consume':
              final saved = await personal(dir, clock: DateTime.now);
              expect(
                saved.book.records.values.any((e) => e.title == '早餐店'),
                isTrue,
              );
              consumed.addAll((args['ids'] as List).cast<String>());
              return null;
            case 'notice':
              notices.add(args as Map);
              return null;
            case 'backupFrame':
              final bytes = args['data'] as Uint8List;
              return args['seal'] == true
                  ? Uint8List.fromList([...List<int>.filled(16, 0), ...bytes])
                  : Uint8List.sublistView(bytes, 16);
            case 'done':
              done = true;
              return null;
          }
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(bridge, null));
        await paymentWorker();
        expect(done, isTrue);
        expect(consumed, automatic ? ['0123456789abcdef0123456789abcdef'] : isEmpty);
        final saved = await personal(dir, clock: DateTime.now);
        expect(
          saved.book.records.values.where((e) => e.title == '早餐店').length,
          automatic ? 1 : 0,
        );
        expect(notices.any((e) => e['kind'] == 'success'), automatic);
        expect(notices.any((e) => e['kind'] == 'review'), !automatic);
        if (automatic) {
          await paymentWorker();
          final again = await personal(dir, clock: DateTime.now);
          expect(
            again.book.records.values.where((e) => e.title == '早餐店').length,
            1,
          );
        }
      },
    );
  }
}

