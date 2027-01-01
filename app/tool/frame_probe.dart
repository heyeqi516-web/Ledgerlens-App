// Standalone release entry point for repeatable gesture measurements.
// Never imported by lib/main.dart. Exercises only the in-memory sample book.
import 'dart:developer' show Timeline;
import 'dart:math' as math;
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/widgets.dart';
import 'package:ledger/main.dart' as app;

final report = <String>[];
void note(String line) {
  report.add(line);
  debugPrint(line);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await measure();
  } catch (error, trace) {
    note('Failed $error');
    note(trace.toString().split('\n').take(4).join('\n'));
  }
  runApp(
    ColoredBox(
      color: const Color(0xff191a1c),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 44, 12, 12),
        child: Text(
          report.join('\n\n'),
          textDirection: TextDirection.ltr,
          style: const TextStyle(
            color: Color(0xfffafafa),
            fontSize: 15,
            height: 1.25,
          ),
        ),
      ),
    ),
  );
}

Future<void> measure() async {
  runApp(const app.Ledger());
  final binding = WidgetsBinding.instance;
  final timings = <FrameTiming>[];
  binding.addTimingsCallback(timings.addAll);
  Future<void> pause(int ms) =>
      Future<void>.delayed(Duration(milliseconds: ms));
  await pause(1750);
  final view = binding.platformDispatcher.views.first;
  final size = view.physicalSize / view.devicePixelRatio;
  Element element(String label) {
    Element? found;
    void visit(Element item) {
      if (item.widget.key == Key(label)) {
        found = item;
      } else if (found == null) {
        item.visitChildren(visit);
      }
    }

    visit(binding.rootElement!);
    if (found == null) throw StateError('Missing $label');
    return found!;
  }

  RenderBox byKey(String label) =>
      element(label).findRenderObject() as RenderBox;

  Offset point(String key, [double at = .5]) {
    final b = byKey(key);
    return b.localToGlobal(Offset(b.size.width / 2, b.size.height * at));
  }

  final deck = point('deck').dy / size.height,
      scale = point('ruler').dy / size.height;
  final hz = view.display.refreshRate;
  final frameUs = (1000000 / (hz > 0 ? hz : 60)).round();
  note(
    'LedgerProbe hz=$hz view=${size.width}x${size.height} deck=$deck ruler=$scale',
  );
  var pointer = 0;
  final bursts = <(int, int)>[];
  // Android FrameTiming and Timeline.now use the monotonic engine clock.
  // Exclude the scripted dwell between gestures, never a slow active frame.
  int startBurst() => Timeline.now - frameUs;
  var tail = 340000;
  void release(int start) => bursts.add((start, Timeline.now + tail));
  Future<void> drag(double y, double width, int steps) async {
    final start = Offset(size.width * (.5 - width / 2), size.height * y);
    final delta = Offset(size.width * width / steps, 0);
    final id = ++pointer;
    final begin = startBurst();
    final time = Stopwatch()..start();
    binding.handlePointerEvent(
      PointerDownEvent(position: start, pointer: id, timeStamp: time.elapsed),
    );
    for (int i = 1; i <= steps; i++) {
      await binding.endOfFrame;
      binding.handlePointerEvent(
        PointerMoveEvent(
          position: start + delta * i.toDouble(),
          delta: delta,
          pointer: id,
          timeStamp: time.elapsed,
        ),
      );
    }
    await binding.endOfFrame;
    binding.handlePointerEvent(
      PointerUpEvent(
        position: start + delta * steps.toDouble(),
        pointer: id,
        timeStamp: time.elapsed,
      ),
    );
    release(begin);
    await pause(480);
  }

  await drag(deck, .36, 27);
  await drag(deck, -.36, 27);
  await drag(scale, .52, 28);
  await drag(scale, -.52, 28);
  await pause(1250);
  Future<void> tap(String key, [double at = .5, double x = .5]) async {
    final b = byKey(key);
    final pos = b.localToGlobal(Offset(b.size.width * x, b.size.height * at));
    final begin = startBurst();
    final id = ++pointer;
    binding.handlePointerEvent(PointerDownEvent(position: pos, pointer: id));
    await pause(43);
    binding.handlePointerEvent(
      PointerUpEvent(
        position: pos,
        pointer: id,
        timeStamp: const Duration(milliseconds: 43),
      ),
    );
    release(begin);
    await pause(590);
  }

  for (final label in [
    'deck',
    'ruler',
    'drawer',
    'wallet',
    'tabs',
    'calendar',
    'cardSwipe',
    'ring',
  ]) {
    tail = label == 'ring' ? 480000 : 340000;
    final ruler = label == 'ruler';
    if (label == 'wallet') {
      await tap('tab-4');
      await pause(1200);
    }
    if (label == 'calendar') {
      await tap('tab-1');
      await pause(1200);
    }
    if (label == 'cardSwipe') {
      await tap('tab-4');
      await tap('bank-2', .1);
      await pause(600);
    }
    if (label == 'ring') {
      await tap('tab-3');
      final scrollable = Scrollable.of(element('classic-summary'));
      scrollable.position.jumpTo(
        math.min(440.0, scrollable.position.maxScrollExtent),
      );
      await pause(250);
      await Scrollable.ensureVisible(element('report-shape'), alignment: .33);
      await pause(650);
    }
    timings.clear();
    bursts.clear();
    for (var i = 0; i < 6; i++) {
      if (label == 'cardSwipe') {
        final y = point('bank-${i.isEven ? 2 : 3}', .14).dy;
        await drag(y / size.height, i.isEven ? -.38 : .38, 16);
        final next = point('bank-${i.isEven ? 3 : 2}', .14).dy;
        if ((next - y).abs() > 6) throw StateError('Wallet did not switch');
        continue;
      }
      if (label == 'ring') {
        final before = (element('report-shape').widget as app.ActionIcon).label;
        await tap('report-shape');
        final after = (element('report-shape').widget as app.ActionIcon).label;
        if (before == after) throw StateError('Report toggle missed');
        continue;
      }
      if (label == 'calendar') {
        await tap('calendar-levels', .5, i.isEven ? 5 / 6 : .5);
        continue;
      }
      if (label == 'drawer') {
        await tap('drawer-grip');
        continue;
      }
      if (label == 'wallet') {
        await tap('bank-0', .12);
        continue;
      }
      if (label == 'tabs') {
        await tap('tab-${[1, 3, 4, 1, 3, 0][i]}');
        continue;
      }
      await drag(
        ruler ? scale : deck,
        (i.isEven ? 1 : -1) * (ruler ? 0.62 : .40),
        ruler ? 30 : 26,
      );
    }
    await pause(1350);
    int burst(FrameTiming f) {
      final t = f.timestampInMicroseconds(FramePhase.vsyncStart);
      return bursts.indexWhere((b) => b.$1 <= t && t <= b.$2);
    }

    final frames = timings.where((f) => burst(f) >= 0).toList();
    if (frames.isEmpty) {
      note('LedgerProbe no timings');
      continue;
    }
    String stats(int Function(FrameTiming) read) {
      final values = frames.map(read).toList()..sort();
      return [50, 90, 95, 99, 100]
          .map(
            (p) => (values[((values.length - 1) * p / 100).round()] / 1000)
                .toStringAsFixed(2),
          )
          .join('/');
    }

    final gaps = <int>[];
    for (int i = 1; i < frames.length; i++) {
      final a = frames[i].timestampInMicroseconds(FramePhase.vsyncStart);
      final b = frames[i - 1].timestampInMicroseconds(FramePhase.vsyncStart);
      if (a > b && burst(frames[i]) == burst(frames[i - 1])) gaps.add(a - b);
    }
    gaps.sort();
    final medianUs = gaps.isEmpty ? frameUs : gaps[gaps.length ~/ 2];
    final peaks = List.filled(bursts.length, 0);
    for (final f in frames) {
      final n = burst(f);
      if (f.totalSpan.inMicroseconds > peaks[n]) {
        peaks[n] = f.totalSpan.inMicroseconds;
      }
    }
    note(
      'LedgerProbe $label n=${frames.length} '
      'build=${stats((f) => f.buildDuration.inMicroseconds)} '
      'raster=${stats((f) => f.rasterDuration.inMicroseconds)} '
      'span=${stats((f) => f.totalSpan.inMicroseconds)} '
      'rasterOver16=${frames.where((f) => f.rasterDuration.inMicroseconds > 16667).length} '
      'medianVsyncUs=$medianUs '
      'peaksMs=${peaks.map((t) => (t / 1000).toStringAsFixed(1)).join("/")} '
      'overBudget=${frames.where((f) => f.buildDuration.inMicroseconds > frameUs || f.rasterDuration.inMicroseconds > frameUs).length} '
      'spanOver33=${frames.where((f) => f.totalSpan.inMicroseconds > 33333).length} '
      'gapMaxMs=${(gaps.fold(0, (a, b) => a > b ? a : b) / 1000).toStringAsFixed(2)} '
      'gapOver25=${gaps.where((d) => d > 25000).length}/${gaps.length}',
    );
  }
  note('LedgerProbe complete');
}
