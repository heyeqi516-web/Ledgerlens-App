import 'dart:async' show Completer, Timer, scheduleMicrotask, unawaited;
import 'dart:io';
import 'dart:typed_data' show Uint32List;
import 'dart:convert';

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show LicenseRegistry, LicenseEntryWithLineBreaks;
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter/rendering.dart' show BoxHitTestResult, RenderProxyBox;
import 'package:flutter/semantics.dart' show SemanticsProperties;
import 'package:flutter/widgets.dart' as widgets show Flow;
import 'package:flutter/gestures.dart'
    show
        DeviceGestureSettings,
        Drag,
        DragStartBehavior,
        GestureDisposition,
        HorizontalDragGestureRecognizer;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'book.dart';
import 'computer_settings.dart';
export 'computer_settings.dart' show agentPrompt;
import 'statement_import.dart';
import 'period.dart';
import 'studio_series.dart';
import 'storage.dart';
import 'services.dart';
import 'calendar_ripples.dart';
import 'tag_motion.dart';
import 'ticket_detents.dart';

part 'dates.dart';
part 'range.dart';

part 'paper.dart';
part 'paper_shadows.dart';
part 'deck.dart';
part 'rolling_ticket.dart';
part 'light.dart';
part 'voucher.dart';
part 'overview.dart';
part 'panels.dart';
part 'receipts.dart';
part 'notice.dart';
part 'appearance.dart';
part 'settings.dart';
part 'setup_checklist.dart';
part 'grid_editor.dart';
part 'category_tiles.dart';
part 'phone_agent.dart';
part 'payments.dart';

part 'summaries.dart';
part 'materials.dart';
part 'classic_home.dart';
part 'studio_home.dart';
part 'studio_outlook.dart';
part 'studio_calendar.dart';
part 'studio_lens.dart';
part 'studio_dates.dart';
part 'studio_statement.dart';
part 'studio_compare.dart';
part 'studio_wheel.dart';
part 'studio_trend.dart';
part 'studio_budget.dart';
part 'date_drag.dart';
part 'studio_window.dart';
part 'studio_picker.dart';
part 'classic_pages.dart';
part 'motion_meter.dart';
part 'classic_day_sheet.dart';
part 'receipt_roll.dart';
part 'classic_calendar.dart';
part 'classic_weather.dart';
part 'classic_report.dart';
part 'classic_insights.dart';
part 'bills.dart';
part 'service_catalog.dart';
part 'loans.dart';
part 'classic_composer.dart';
part 'studio_exchange.dart';
part 'classic_catalog.dart';
part 'merchant_shortcuts.dart';
part 'merchant_editor.dart';
part 'classic_templates.dart';
part 'classic_date_input.dart';
part 'classic_summary.dart';
part 'classic_wallet.dart';
part 'seal.dart';
part 'account_marks.dart';
part 'account_editor.dart';
part 'mark_picker.dart';
part 'brand_cache.dart';
part 'classic_face.dart';
part 'recovery.dart';
part 'home_widgets.dart';
part 'reminders.dart';
part 'pages.dart';
part 'calendar_zoom.dart';
part 'charts.dart';
part 'wallet.dart';
part 'cards.dart';
part 'dock.dart';
part 'components.dart';
part 'library.dart';
part 'composer.dart';
part 'keypad.dart';
part 'catalog.dart';
part 'plans.dart';
part 'debts.dart';
part 'budgets.dart';
part 'insights.dart';
part 'lookup.dart';
part 'return_route.dart';
part 'classic_search.dart';
part 'assistant.dart';
part 'assistant_setup.dart';
part 'connections.dart';
part 'classic_assistant.dart';
part 'classic_connections.dart';
part 'classic_metrics.dart';
part 'weather.dart';
part 'atmosphere.dart';

// The APK identity and this switch share one Flutter build argument.
// The early planG prototype remains available to deterministic tests only.
const _studioBuild = bool.fromEnvironment('LEDGER_G');
const device = MethodChannel('dev.sierror.ledger/device');
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'Ledger',
    ], await rootBundle.loadString('assets/AGPL-3.0.txt'));
    yield LicenseEntryWithLineBreaks(const [
      'Lucide',
    ], await rootBundle.loadString('assets/Lucide-LICENSE.txt'));
  });
  try {
    final path = await device.invokeMethod<String>('directory');
    final lib = Library.onDevice(Directory(path!));
    await lib.open();
    runApp(Ledger(library: lib));
  } catch (_) {
    runApp(const _RecoveryApp());
  }
}

const ink = Color(0xff252328);
const vermilion = Color(0xffdd4632);
const jade = Color(0xff007969);
const faint = Color(0xff716d72);
const nightInk = Color(0xfff7f3ec);
const nightFaint = Color(0xffbcb6b2);
const paper = Color(0xfffffefa);
const charcoal = Color(0xff323033);

Color mix(Color a, Color b, double t) => Color.lerp(a, b, t.clamp(0, 1))!;
double unit(num v) => v.toDouble().clamp(0, 1);
double ease(double v) => Curves.easeOutCubic.transform(unit(v));

class _Design extends InheritedWidget {
  const _Design(this.classic, this.studio, {this.brands, required super.child});
  final BrandCache? brands;
  final bool studio;
  final bool classic;
  @override
  bool updateShouldNotify(_Design old) =>
      classic != old.classic || studio != old.studio;
}

extension Appearance on BuildContext {
  bool get classic =>
      dependOnInheritedWidgetOfExactType<_Design>()?.classic ?? false;
  bool get studio =>
      dependOnInheritedWidgetOfExactType<_Design>()?.studio ?? false;
  Color get link => studio
      ? (dark ? const Color(0xff88beff) : const Color(0xff155caa))
      : dark
      ? const Color(0xff6aa9ff)
      : const Color(0xff0462db);
  bool get dark => Theme.of(this).brightness == Brightness.dark;
  Color get text => studio
      ? (dark ? const Color(0xfff2f5fc) : const Color(0xff192433))
      : classic
      ? (dark ? const Color(0xfff7f7f9) : const Color(0xff1b1b1f))
      : dark
      ? nightInk
      : ink;
  Color get secondary => studio
      ? (dark ? const Color(0xffa9b5c7) : const Color(0xff59677a))
      : classic
      ? (dark ? const Color(0xffacabb1) : const Color(0xff696970))
      : dark
      ? nightFaint
      : faint;
  Color get positive => classic
      ? (dark ? const Color(0xff68d995) : const Color(0xff107944))
      : dark
      ? const Color(0xff79dfc4)
      : jade;
  Color get sheet => studio
      ? (dark ? const Color(0xff10151d) : const Color(0xfff4f6f9))
      : classic
      ? (dark ? const Color(0xff0c0c0e) : const Color(0xfff2f2f6))
      : dark
      ? const Color(0xff212024)
      : const Color(0xfff5f3f0);
  Color get surface => studio
      ? (dark ? const Color(0xff1d2532) : const Color(0xfffffefc))
      : classic
      ? (dark ? const Color(0xff1c1c1e) : Colors.white)
      : dark
      ? charcoal
      : paper;
  Color get accent => dark ? const Color(0xffff8873) : vermilion;
}

TextStyle type(
  double size, {
  FontWeight weight = FontWeight.w500,
  Color? color,
  double spacing = 0,
  double height = 1.18,
}) => TextStyle(
  fontSize: size,
  color: color,
  letterSpacing: spacing,
  fontWeight: weight,
  height: height,
  fontFeatures: const [ui.FontFeature.tabularFigures()],
);
const strong = FontWeight.w700;
const semibold = FontWeight.w600;

// Historical pool and split-dock benchmarks opt in explicitly. Product
// builds always use the unified navigation and zoomable calendar.
bool _referenceSurface = false;
@visibleForTesting
void useReferenceSurface(bool enabled) {
  assert(() {
    _referenceSurface = enabled;
    return true;
  }());
}

class Ledger extends StatefulWidget {
  const Ledger({
    this.library,
    this.planG = false,
    this.studio = _studioBuild,
    super.key,
  });
  final bool studio;
  final bool planG;
  final Library? library;
  @override
  State<Ledger> createState() => _LedgerState();
}

class _LedgerState extends State<Ledger> {
  late ThemeMode mode = ThemeMode.values.firstWhere(
    (m) => m.name == widget.library?.preferences['theme'],
    orElse: () => ThemeMode.system,
  );
  GlobalKey<_OverviewState> home = GlobalKey<_OverviewState>();
  final _writing = ValueNotifier<WriteStage?>(null);
  BrandCache? brands;
  // An old preview preference must never switch an installed APK to
  // the test fixture. Both editions use the production ledger and shell.
  bool get classic => modern || !widget.planG;
  // One production layout. Explicit constructor variants are kept for fixtures.
  bool get modern => widget.library == null && widget.studio;

  @override
  void dispose() {
    brands?.dispose();
    _writing.dispose();
    if (widget.library != null) device.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (widget.library != null) {
      if (Platform.isAndroid) {
        brands = BrandCache(widget.library!.preferences, () async {
          final dir = await device.invokeMethod<String>('iconCache');
          return dir == null ? null : Directory(dir);
        }, () async => await device.invokeMethod<bool>('iconWifi') ?? false);
      }
      device.setMethodCallHandler((call) async {
        if (call.method == 'iconWifiChanged') {
          brands?.wifiChanged(call.arguments == true);
        } else if (call.method == 'paymentAvailable') {
          unawaited(home.currentState?.refreshPayments());
        } else if (call.method == 'routeAvailable') {
          await home.currentState?.externalAction();
        }
        return null;
      });
    }
    _grain().then((image) {
      if (mounted) setState(() => _stock = image);
    });
  }

  ThemeData theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final colors =
        ColorScheme.fromSeed(
          seedColor: modern ? const Color(0xff2465ba) : vermilion,
          brightness: brightness,
        ).copyWith(
          primary: modern
              ? (dark ? const Color(0xff88beff) : const Color(0xff155caa))
              : classic
              ? (dark ? const Color(0xff6aa9ff) : const Color(0xff0064df))
              : dark
              ? const Color(0xffff917e)
              : const Color(0xffaf3724),
          surface: dark ? charcoal : paper,
          onSurface: classic
              ? (dark ? const Color(0xfff7f7f9) : const Color(0xff1b1b1f))
              : null,
        );
    return ThemeData(
      colorScheme: colors,
      scaffoldBackgroundColor: dark ? charcoal : paper,
      splashFactory: NoSplash.splashFactory,
      dividerColor: dark ? Colors.white12 : Colors.black12,
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: modern
            ? (dark ? const Color(0xff151b24) : const Color(0xfff4f6f9))
            : classic
            ? (dark ? const Color(0xff242428) : const Color(0xfff2f2f6))
            : dark
            ? const Color(0xff212024)
            : const Color(0xfff5f3f0),
        surfaceTintColor: Colors.transparent,
        showDragHandle: false,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    key: ValueKey(modern),
    title: _studioBuild ? 'Ledger G' : 'Ledgerlens',
    builder: (_, child) => _Design(
      classic,
      modern,
      brands: brands,
      child: widget.library == null
          ? child!
          : _WriteStatus(
              status: _writing,
              retry: () async {
                await home.currentState?.persist();
              },
              child: child!,
            ),
    ),
    debugShowCheckedModeBanner: false,
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: theme(Brightness.light),
    darkTheme: theme(Brightness.dark),
    themeMode: mode,
    home: Overview(
      key: home,
      brands: brands,
      classic: classic,
      studio: modern,
      library: widget.library,
      writeStatus: _writing,
      restart: () {
        _writing.value = null;
        setState(() => home = GlobalKey<_OverviewState>());
      },
      mode: mode,
      changeMode: (value) => setState(() => mode = value),
      stock: _stock,
    ),
  );
}

class Amount extends StatelessWidget {
  const Amount(
    this.fen, {
    super.key,
    required this.size,
    this.sign = '',
    this.unit = 'CNY',
    this.hidden = false,
    this.color,
    this.align = Alignment.center,
  });
  final int fen;
  final String sign, unit;
  final double size;
  final Color? color;
  final bool hidden;
  final Alignment align;
  @override
  Widget build(BuildContext context) {
    final a = rawUnits(
      fen.abs(),
      places(unit),
      group: true,
      compact: places(unit) > 2,
    ).split('.');
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: align,
      child: Text.rich(
        TextSpan(
          style: type(
            size,
            weight: context.classic ? strong : semibold,
            spacing: context.classic && size >= 32
                ? -size * .003
                : -size * .037,
            height: 1.1,
            color: color ?? context.text,
          ),
          children: hidden
              ? [const TextSpan(text: '••••')]
              : [
                  TextSpan(
                    text: '$sign${symbolOf(unit)}',
                    style: TextStyle(fontSize: size * .56, letterSpacing: -.55),
                  ),
                  TextSpan(text: ' ${a.first}'),
                  if (a.length > 1)
                    TextSpan(
                      text: '.${a.last}',
                      style: TextStyle(
                        fontSize: size * (context.classic ? .57 : .63),
                        letterSpacing: context.classic && size >= 32
                            ? -.16
                            : -.7,
                      ),
                    ),
                ],
        ),
        maxLines: 1,
      ),
    );
  }
}

// Semantics and a forgiving hit area for icon-only controls.
class ActionIcon extends StatelessWidget {
  const ActionIcon(
    this.icon,
    this.label,
    this.tap, {
    super.key,
    this.fill,
    this.fg,
    this.size = 23,
    this.extent = 48,
    this.spokenLabel,
    this.hold,
    this.raised = false,
    this.glyph,
  });
  final Widget? glyph;
  final IconData icon;
  final String label;
  final VoidCallback tap;
  final VoidCallback? hold;
  final Color? fill, fg;
  final double size, extent;
  final String? spokenLabel;
  final bool raised;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: spokenLabel ?? label,
    child: GestureDetector(
      onTap: tap,
      onLongPress: hold,
      behavior: HitTestBehavior.opaque,
      child: SizedBox.square(
        dimension: extent,
        child: Center(
          child: CustomPaint(
            painter: raised
                ? const _PaperShadows(
                    23,
                    BoxShadow(
                      color: Color(0x130e0a07),
                      offset: Offset(0, 4),
                      blurRadius: 10,
                    ),
                    BoxShadow(
                      color: Color(0x060e0a07),
                      offset: Offset(0, 1),
                      blurRadius: 2,
                    ),
                  )
                : null,
            child: Container(
              width: raised ? (context.classic ? 46 : 43) : 40,
              height: raised ? (context.classic ? 46 : 43) : 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: fill,
                border: fill == null
                    ? null
                    : Border.all(
                        width: .7,
                        color: Colors.white.withValues(
                          alpha: context.dark ? 0.12 : .8,
                        ),
                      ),
              ),
              child: glyph ?? Icon(icon, size: size, color: fg ?? context.text),
            ),
          ),
        ),
      ),
    ),
  );
}

Widget fitText(
  String value,
  TextStyle style, {
  Alignment alignment = Alignment.center,
}) => FittedBox(
  fit: BoxFit.scaleDown,
  alignment: alignment,
  child: Text(value, maxLines: 1, style: style),
);
