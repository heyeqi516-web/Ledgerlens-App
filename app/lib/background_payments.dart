part of 'main.dart';

@pragma('vm:entry-point')
Future<void> paymentWorker() async {
  WidgetsFlutterBinding.ensureInitialized();
  const bridge = MethodChannel('dev.sierror.ledger/background');
  try {
    final path = await bridge.invokeMethod<String>('directory');
    if (path == null) return;
    final lib = Library.onDevice(
      Directory(path),
      vault: BackupVault((seal, scope, bytes) async {
        final data = await bridge.invokeMethod<Uint8List>('backupFrame', {
          'seal': seal,
          'scope': scope,
          'data': bytes,
        });
        if (data == null) throw const FormatException('后台备份失败');
        return data;
      }),
    );
    await lib.open();
    if (lib.demo || lib.failed) return;
    final b = lib.book;
    final scope = b.options['payment.scope'] as String? ?? '';
    final posted = <Entry>[];
    final consumed = <String>[];
    bool review = false, duplicate = false;
    if (scope.isNotEmpty) {
      final raw = await bridge.invokeMapMethod<String, dynamic>('read', scope);
      if (raw?['configured'] == true && raw?['granted'] == true) {
        for (final value
            in jsonDecode(raw?['rows'] as String? ?? '[]') as List) {
          final row = PaymentReceipt.read(value);
          if (row == null) continue;
          if (row.processed(b)) {
            consumed.add(row.id);
            continue;
          }
          if (row.canPost(b)) {
            try {
              posted.add(row.post(b));
              consumed.add(row.id);
            } on FormatException {
              review = true;
            }
          } else {
            duplicate = duplicate || row.possibleDuplicate(b);
            review = true;
          }
        }
      }
    }
    if (b.options['postDue'] == true) {
      b.postDue(
        start: parseDate(b.options['autoFrom'] ?? '') ?? 0,
        onPost: posted.add,
      );
    }
    final ok = posted.isEmpty && consumed.isEmpty ? true : await lib.save();
    if (!ok) {
      await bridge.invokeMethod<void>('notice', {'kind': 'failure'});
      return;
    }
    if (consumed.isNotEmpty) {
      await bridge.invokeMethod<void>('consume', {
        'scope': scope,
        'ids': consumed,
      });
    }
    for (final e in posted) {
      await bridge.invokeMethod<void>('notice', {
        'kind': 'success',
        'id': e.id,
        if (lib.preferences['hidden'] != true) 'merchant': e.title,
        if (lib.preferences['hidden'] != true) 'amount': e.amount(false),
        'platform': '自动记账',
        if (lib.preferences['hidden'] != true) 'category': e.subtype,
      });
    }
    if (review) {
      await bridge.invokeMethod<void>('notice', {
        'kind': duplicate ? 'duplicate' : 'review',
        'fingerprint': 'pending',
      });
    }
  } catch (_) {
    await bridge.invokeMethod<void>('notice', {
      'kind': 'review',
      'fingerprint': 'retry',
    });
  } finally {
    await bridge.invokeMethod<void>('done');
  }
}
