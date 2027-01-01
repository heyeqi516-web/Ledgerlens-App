part of 'main.dart';

// Only vertical travel matters. Two thresholds avoid repeated haptics when
// the finger hovers near the cancellation boundary.
bool _voiceCancelAt(double dy, bool cancelling) =>
    cancelling ? dy < -48 : dy <= -64;

extension _TranscriptReview on _OverviewState {
  Future<String?> reviewTranscript(String words) async {
    final original = book;
    final epoch = privacyEpoch.value;
    bool current() =>
        mounted &&
        identical(book, original) &&
        epoch == privacyEpoch.value &&
        !hidden;
    if (!current()) return null;
    var value = words;
    final result = await panel<String>(
      context.english ? 'Review text' : '校对文字',
      (ctx) {
        if (!current()) {
          return emptyMessage(ctx.english ? 'Amounts hidden' : '金额已隐藏');
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              key: const Key('voice-review-text'),
              initialValue: words,
              autofocus: true,
              maxLength: 280,
              minLines: 2,
              maxLines: 5,
              autocorrect: false,
              enableSuggestions: true,
              hintLocales: ctx.writingLocales,
              enableIMEPersonalizedLearning: false,
              onChanged: (v) => value = v,
              style: type(17, height: 1.5, color: ctx.text),
              decoration: InputDecoration(
                hintText: ctx.english ? 'What did you spend?' : '昨天打车 36 块，用微信',
                filled: true,
                counterText: '',
                fillColor: ctx.surface,
                border: OutlineInputBorder(
                  borderSide: BorderSide.none,
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
            const SizedBox(height: 16),
            _Button(
              ctx.english ? 'Fill draft' : '填入草稿',
              () {
                if (!current() || ModalRoute.isCurrentOf(ctx) != true) return;
                if (value.trim().isEmpty) {
                  notice(ctx.english ? 'Enter some text' : '请输入文字');
                  return;
                }
                Navigator.pop(ctx, value.trim());
              },
              primary: true,
              fill: true,
            ),
          ],
        );
      },
    );
    return current() ? result : null;
  }
}

/// Own the gesture until pointer up, even if the recognizer finishes first.
/// The overlay is paint only. It never takes focus or pushes a route.
class _PressToSpeak extends StatefulWidget {
  const _PressToSpeak({
    required this.owner,
    required this.child,
    required this.onText,
    this.onAccessible,
  });
  final _OverviewState owner;
  final Widget child;
  final ValueChanged<String> onText;
  final VoidCallback? onAccessible;
  @override
  State<_PressToSpeak> createState() => _PressToSpeakState();
}

class _PressToSpeakState extends State<_PressToSpeak> {
  final portal = OverlayPortalController();
  final meter = ValueNotifier<double>(0);
  _OverviewState get owner => widget.owner;
  int generation = 0;
  bool down = false;
  bool cancelling = false;
  String? text;
  Offset anchor = Offset.zero;
  late int epoch;
  late LedgerBook source;
  Timer? timeout, silence;
  bool get active => owner.heldVoice == this;

  void level(double value) {
    if (!mounted || !down || !active || !value.isFinite || text != null) return;
    // The first audio frame can precede the recognizer's ready event.
    // Empty text means ready, even for a completely silent frame. Keep
    // transcription independent of all subsequent level repaints.
    owner.speechProgress.value ??= '';
    // The native channel reports linear RMS × 10. Ignore the microphone
    // noise floor, then expand the useful range of ordinary speech.
    final normalized = ((value - .016) / .61).clamp(0.0, 1.0);
    meter.value = math.pow(normalized, .66).toDouble();
    silence?.cancel();
    if (meter.value > 0) {
      silence = Timer(const Duration(milliseconds: 170), () => meter.value = 0);
    }
  }

  void begin(LongPressStartDetails event) {
    if (owner.heldVoice != null || ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    final ticket = ++generation;
    owner.heldVoice = this;
    epoch = owner.privacyEpoch.value;
    source = owner.book;
    owner.speechProgress.value = null;
    meter.value = 0;
    anchor = event.globalPosition;
    down = true;
    cancelling = false;
    owner.privacyEpoch.addListener(_privacyChanged);
    text = null;
    owner.press();
    portal.show();
    unawaited(listen(ticket));
  }

  Future<void> listen(int ticket) async {
    try {
      final result = await device.invokeMethod<String>('holdDictation');
      if (!mounted || ticket != generation || !active) return;
      if (result == null) {
        clear();
        return;
      }
      text = result.trim();
      if (!down) {
        deliver();
      } else {
        setState(() {});
      }
    } on PlatformException catch (e) {
      if (!mounted || ticket != generation || !active) return;
      final missing = e.code == 'speechMissing' && !cancelling;
      clear();
      if (missing && owner.mounted && ModalRoute.isCurrentOf(context) == true) {
        await owner._offerSpeechPack();
      } else if (e.code != 'permission' && e.code != 'speechMissing') {
        final message = e.message;
        owner.notice(
          context.english
              ? switch (message) {
                  '麦克风未开启' => 'Allow microphone access to use voice input',
                  '麦克风不可用，请重试' => 'Microphone unavailable. Try again.',
                  '语音识别失败，请重试' => 'Try speaking again',
                  _ => 'Voice input unavailable',
                }
              : message ?? '语音暂不可用',
        );
      }
    } on MissingPluginException {
      if (mounted && ticket == generation && active) {
        clear();
        owner.notice(context.english ? 'Voice input unavailable' : '语音暂不可用');
      }
    }
  }

  void _privacyChanged() {
    if (active && epoch != owner.privacyEpoch.value) abort();
  }

  void move(Offset point) {
    if (!down || !active) return;
    final next = _voiceCancelAt(point.dy - anchor.dy, cancelling);
    if (next == cancelling) return;
    owner.tick();
    setState(() => cancelling = next);
  }

  void end(LongPressEndDetails event) {
    if (!active || !down) return;
    move(event.globalPosition);
    if (cancelling) {
      abort();
      return;
    }
    silence?.cancel();
    meter.value = 0;
    setState(() => down = false);
    owner.tick();
    if (text != null) {
      deliver();
      return;
    }
    timeout = Timer(const Duration(seconds: 10), () {
      if (!mounted || !active) return;
      abort();
      owner.notice(context.english ? 'Try speaking again' : '没听清，请再说一次');
    });
    unawaited(signal('finishDictation'));
  }

  Future<void> signal(String name) async {
    try {
      await device.invokeMethod<void>(name);
    } on Exception {
      // A cancelled platform call may already have closed its recorder.
    }
  }

  void deliver() {
    final value = text;
    clear();
    if (!mounted ||
        !owner.mounted ||
        value == null ||
        !identical(source, owner.book) ||
        owner.privacyEpoch.value != epoch ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    if (value.isEmpty) {
      owner.notice(context.english ? 'Try speaking again' : '没听清，请再说一次');
      return;
    }
    widget.onText(value);
  }

  void clear({bool disposing = false}) {
    ++generation;
    timeout?.cancel();
    silence?.cancel();
    text = null;
    down = false;
    if (!active) return;
    owner.privacyEpoch.removeListener(_privacyChanged);
    owner.heldVoice = null;
    if (!disposing) {
      portal.hide();
      owner.speechProgress.value = null;
    }
  }

  void abort({bool disposing = false}) {
    if (!active) return;
    clear(disposing: disposing);
    unawaited(signal('cancelDictation'));
  }

  @override
  void dispose() {
    abort(disposing: true);
    meter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OverlayPortal(
    controller: portal,
    overlayChildBuilder: (ctx) => Positioned.fill(
      child: IgnorePointer(
        child: TweenAnimationBuilder<double>(
          duration: Duration(milliseconds: owner.reduce ? 0 : 165),
          curve: Curves.easeOutCubic,
          tween: Tween(begin: 0, end: 1),
          builder: (_, t, content) => ColoredBox(
            color: Colors.black.withValues(alpha: t * .26),
            child: Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(ctx).bottom,
              ),
              child: SafeArea(
                minimum: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 8,
                ),
                child: Center(
                  child: Transform.scale(
                    scale: .94 + .06 * t,
                    child: Opacity(opacity: t, child: content),
                  ),
                ),
              ),
            ),
          ),
          child: RepaintBoundary(
            child: _ListeningStrip(
              transcript: owner.speechProgress,
              meter: meter,
              finalText: text,
              cancel: cancelling,
              down: down,
              hidden: owner.hidden,
              reduce: owner.reduce,
            ),
          ),
        ),
      ),
    ),
    child: Semantics(
      onLongPress: widget.onAccessible,
      hint: context.uiLabel('按住说话'),
      child: Listener(
        onPointerCancel: (_) => abort(),
        child: RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          gestures: {
            LongPressGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<
                  LongPressGestureRecognizer
                >(
                  () => LongPressGestureRecognizer(
                    duration: const Duration(milliseconds: 340),
                  ),
                  (recognizer) {
                    recognizer
                      ..onLongPressStart = begin
                      ..onLongPressMoveUpdate = (e) {
                        move(e.globalPosition);
                      }
                      ..onLongPressEnd = end
                      ..onLongPressCancel = () {
                        if (down) abort();
                      };
                  },
                ),
          },
          child: TooltipVisibility(visible: false, child: widget.child),
        ),
      ),
    ),
  );
}

class _ListeningStrip extends StatelessWidget {
  const _ListeningStrip({
    required this.transcript,
    required this.meter,
    required this.finalText,
    required this.cancel,
    required this.down,
    required this.hidden,
    required this.reduce,
  });
  final ValueNotifier<String?> transcript;
  final ValueNotifier<double> meter;
  final String? finalText;
  final bool cancel, down, hidden, reduce;

  Widget _words(BuildContext ctx, String? partial, Widget? child) {
    final words = finalText ?? partial ?? '';
    if (words.isEmpty) return const SizedBox.shrink();
    // Keep one fade for the whole utterance. Revisions replace
    // the text in place; hiding/cancelling unmounts it at once.
    return SizedBox(
      height: MediaQuery.textScalerOf(ctx).scale(16) * 2.7,
      child: Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: .68, end: 1),
          duration: Duration(milliseconds: reduce ? 0 : 125),
          curve: Curves.easeOut,
          builder: (_, opacity, child) => Opacity(
            key: const Key('hold-words'),
            opacity: opacity,
            child: child,
          ),
          // The newest line stays in the two-line window even
          // if recognition revises the preceding words.
          child: SingleChildScrollView(
            key: const Key('hold-transcript'),
            reverse: true,
            primary: false,
            physics: const NeverScrollableScrollPhysics(),
            child: Text(
              words,
              textAlign: TextAlign.center,
              style: type(16, height: 1.3, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final en = context.english;
    final speed = Duration(milliseconds: reduce ? 0 : 145);
    final accent = cancel ? const Color(0xffffa29f) : const Color(0xff8fc5ff);
    final title = cancel
        ? (en ? 'Release to cancel' : '松开取消')
        : (en ? 'Transcribing' : '识别中');

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 344),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: AnimatedContainer(
          key: const Key('hold-voice'),
          duration: speed,
          curve: Curves.easeOutCubic,
          width: (MediaQuery.sizeOf(context).width - 36).clamp(252.0, 344.0),
          padding: const EdgeInsets.fromLTRB(20, 21, 20, 16),
          decoration: BoxDecoration(
            color: cancel ? const Color(0xff42242c) : const Color(0xff172334),
            border: Border.all(color: accent.withValues(alpha: .23)),
            borderRadius: BorderRadius.circular(30),
            boxShadow: const [
              BoxShadow(
                color: Color(0x3d000000),
                blurRadius: 28,
                offset: Offset(0, 12),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                liveRegion: true,
                child: fitText(
                  title,
                  type(18, color: Colors.white, weight: strong),
                ),
              ),
              const SizedBox(height: 7),
              RepaintBoundary(
                child: _VoiceWave(
                  meter: meter,
                  listening: down && finalText == null && !cancel,
                  color: accent,
                  reduce: reduce,
                ),
              ),
              AnimatedSize(
                duration: speed,
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!hidden && !cancel)
                      ValueListenableBuilder(
                        valueListenable: transcript,
                        builder: _words,
                      ),
                    if (down && !cancel)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: fitText(
                          en ? 'Slide up to cancel' : '上滑取消',
                          type(13, color: const Color(0xffbdcadb)),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Each pair of bars represents a delayed copy of a measured sample. A
// short attack and longer release give speech shape even at 10 Hz. No
// oscillator, timer-driven idle animation or repeated layout of the panel.
class _VoiceWave extends StatefulWidget {
  const _VoiceWave({
    required this.meter,
    required this.listening,
    required this.color,
    required this.reduce,
  });
  final ValueNotifier<double> meter;
  final bool listening, reduce;
  final Color color;
  @override
  State<_VoiceWave> createState() => _VoiceWaveState();
}

class _VoiceWaveState extends State<_VoiceWave>
    with SingleTickerProviderStateMixin {
  late final clock = AnimationController(vsync: this, value: 1);
  final samples = List<double>.filled(5, 0);
  final from = List<double>.filled(11, 0), to = List<double>.filled(11, 0);

  @override
  void initState() {
    super.initState();
    widget.meter.addListener(sample);
    sample();
  }

  @override
  void didUpdateWidget(_VoiceWave old) {
    super.didUpdateWidget(old);
    if (old.listening != widget.listening || old.reduce != widget.reduce) {
      sample();
    }
  }

  double at(int i) {
    final t = clock.value;
    final progress = from[i] < to[i]
        ? Curves.easeOutBack.transform(t)
        : Curves.easeOutCubic.transform(t);
    return from[i] + (to[i] - from[i]) * progress;
  }

  void sample() {
    final v = widget.listening ? widget.meter.value : 0.0;
    final rising = v > samples.first;
    for (var i = samples.length - 1; i > 0; i--) {
      samples[i] = v == 0 ? 0 : samples[i - 1];
    }
    samples[0] = v;
    for (var i = 0; i < to.length; i++) {
      from[i] = at(i);
      final weight = 1 - .65 * i / 10;
      // Alternate emphasis between adjacent columns, with the strongest
      // response in the middle and older samples spreading to the edges.
      final recent = samples[(i * .4).floor()];
      to[i] = (.62 * recent + .38 * v) * weight * (i.isEven ? 1 : .74);
    }
    if (widget.reduce ||
        !widget.listening ||
        v == 0 && from.every((a) => a == 0)) {
      clock.stop();
      clock.value = 1;
      return;
    }
    clock.duration = Duration(milliseconds: rising ? 122 : 190);
    clock.forward(from: 0);
  }

  @override
  void dispose() {
    widget.meter.removeListener(sample);
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    key: const Key('hold-wave'),
    size: const Size(189, 54),
    painter: _VoiceWavePainter(clock, at, widget.color),
  );
}

class _VoiceWavePainter extends CustomPainter {
  _VoiceWavePainter(Animation<double> run, this.at, this.color)
    : super(repaint: run);
  final double Function(int) at;
  final Color color;
  double heightAt(int index) => 4 + 47 * at(index).clamp(0.0, 1.0);
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..color = color;
    for (var i = -10; i <= 10; i++) {
      final x = size.width / 2 + i * (size.width - 6) / 20;
      final half = (heightAt(i.abs()) - 4) / 2;
      canvas.drawLine(
        Offset(x, size.height / 2 - half),
        Offset(x, size.height / 2 + half + .01),
        pen,
      );
    }
  }

  @override
  bool shouldRepaint(_VoiceWavePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.at != at;
}
