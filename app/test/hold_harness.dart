import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/main.dart' show Overview;

/// Keep exercising the alternative shortcut explicitly, independent of defaults.
Future<void> selectQuickHold(WidgetTester t) async {
  final dynamic owner = t.state(find.byType(Overview));
  owner.change(() {
    owner.prefs['holdVoice'] = false;
  });
  await t.pumpAndSettle();
}
