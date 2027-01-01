part of 'main.dart';

// The decoder supplies premultiplied RGBA. Flood from the canvas perimeter
// only: white lettering and counters enclosed by colored pixels must survive.
bool liftMarkBorder(Uint8List pixels, int w, int h) {
  final count = w * h;
  if (w < 4 || h < 4 || pixels.length != count * 4) return false;
  final state = Uint8List(count);
  final queue = Uint32List(count);
  int tail = 0, pale = 0, solid = 0;
  void add(int p) {
    if (state[p] != 0) return;
    final k = p * 4;
    final a = pixels[k + 3];
    if (a < 16) {
      state[p] = 1;
    } else {
      final r = pixels[k], g = pixels[k + 1], b = pixels[k + 2];
      final low = math.min(r, math.min(g, b));
      final high = math.max(r, math.max(g, b));
      // App store tiles may have a hairline gray outline between their
      // transparent corners and white background.
      final edge = p < w || p >= count - w || p % w == 0 || p % w == w - 1;
      final rim =
          (high - low) * 255 <= a * 17 &&
          (a < 232 || edge || low * 255 >= a * 196 && a < 255);
      if (!rim && (low * 255 < a * 233 || (high - low) * 255 > a * 17)) {
        state[p] = 3;
        return;
      }
      state[p] = 2;
      if (low * 255 >= a * 233) pale++;
    }
    queue[tail++] = p;
  }

  for (var i = 0; i < w; i++) {
    add(i);
    add(count - w + i);
  }
  for (var i = 1; i < h - 1; i++) {
    add(w * i);
    add(w * i + w - 1);
  }
  if (tail < (2 * w + 2 * h - 4) * .68) return false;
  final corners = [
    0,
    w - 1,
    count - w,
    count - 1,
  ].where((p) => state[p] != 3).length;
  if (corners < 3) return false;
  for (var i = 0; i < tail; i++) {
    final p = queue[i];
    if (p % w != 0) add(p - 1);
    if (p % w != w - 1) add(p + 1);
    if (p >= w) add(p - w);
    if (p < count - w) add(p + w);
  }
  if (pale < count * .025 || tail > count * .975) return false;
  for (var p = 0; p < count; p++) {
    if ((state[p] == 0 || state[p] == 3) && pixels[4 * p + 3] > 96) solid++;
  }
  if (solid < count * .022) return false;
  for (var i = 0; i < tail; i++) {
    final src = queue[i] * 4;
    pixels[src] = pixels[src + 1] = pixels[src + 2] = pixels[src + 3] = 0;
  }
  // Remove the pale matte mixed into antialiased edges. Only touch the
  // outermost pixel when there is a darker reference immediately behind it.
  for (var p = 0; p < count; p++) {
    if (state[p] != 3) continue;
    final k = p * 4;
    if (pixels[k + 3] < 250) continue;
    final low = math.min(pixels[k], math.min(pixels[k + 1], pixels[k + 2]));
    if (low < 36) continue;
    int behind = -1;
    if (p % w > 0 && p % w < w - 1) {
      if (state[p - 1] == 2) behind = p + 1;
      if (state[p + 1] == 2) behind = p - 1;
    }
    if (behind < 0 && p >= w && p < count - w) {
      if (state[p - w] == 2) behind = p + w;
      if (state[p + w] == 2) behind = p - w;
    }
    if (behind < 0 || state[behind] != 0 || pixels[behind * 4 + 3] < 250) {
      continue;
    }
    final b = behind * 4;
    final ref = math.min(pixels[b], math.min(pixels[b + 1], pixels[b + 2]));
    if (ref + 24 > low) continue;
    final a = ((255 - low) * 255 / (255 - ref)).round();
    if (a < 12) continue;
    bool aligned = true;
    for (int j = 0; j < 3; j++) {
      if (((255 - pixels[k + j]) * 255 - (255 - pixels[b + j]) * a).abs() >
          25 * 255) {
        aligned = false;
      }
    }
    if (!aligned) continue;
    pixels[k + 3] = a;
    for (int j = 0; j < 3; j++) {
      pixels[k + j] = (pixels[b + j] * a + 127) ~/ 255;
    }
  }
  return true;
}

// Ignore almost invisible shadows, while keeping thin strokes and detached
// details. A full-bleed tile keeps its intentional edges and corner radius.
Rect markBounds(Uint8List rgba, int w, int h) {
  var left = w, top = h, right = -1, bottom = -1;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (rgba[(y * w + x) * 4 + 3] < 42) continue;
      if (x < left) left = x;
      if (x > right) right = x;
      if (y < top) top = y;
      if (y > bottom) bottom = y;
    }
  }
  if (right < left || bottom < top) throw const FormatException('图标为空');
  return Rect.fromLTRB(
    left.toDouble(),
    top.toDouble(),
    right + 1.0,
    bottom + 1.0,
  );
}

typedef MarkArt = ({Uint8List original, Uint8List? lifted});

extension NormalizedMark on MarkArt {
  Uint8List get preferred => lifted ?? original;
}

// Only for known monochrome sources. A tint needs a glyph alpha mask,
// not the silhouette of an opaque badge with a letter painted on it.
bool _liftMonoBadge(Uint8List rgba) {
  int light = 0, dark = 0;
  for (int i = 0; i < rgba.length; i += 4) {
    final a = rgba[i + 3];
    if (a < 128) continue;
    final sum = rgba[i] + rgba[i + 1] + rgba[i + 2];
    if (sum > 2.4 * a) light++;
    if (sum < .6 * a) dark++;
  }
  if (math.min(light, dark) < rgba.length / 4 * .012) return false;
  final whiteGlyph = dark > light;
  for (int i = 0; i < rgba.length; i += 4) {
    final value = (rgba[i] + rgba[i + 1] + rgba[i + 2]) ~/ 3;
    rgba[i + 3] = whiteGlyph ? value : rgba[i + 3] - value;
    rgba[i] = rgba[i + 1] = rgba[i + 2] = 0;
  }
  return true;
}

Future<MarkArt> prepareMark(
  Uint8List bytes, {
  bool brand = false,
  bool monochrome = false,
  bool keepOriginal = true,
}) async {
  if (bytes.length > 768 * 1024 || !supportedMark(bytes)) {
    throw const FormatException();
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  late ui.Image input;
  try {
    final desc = await ui.ImageDescriptor.encoded(buffer);
    try {
      final w = desc.width, h = desc.height;
      if ((brand && !brandSizeOk(w, h) && !reviewedSmallMark(bytes)) ||
          w < 12 ||
          h < 12 ||
          w > 3072 ||
          h > 3072 ||
          w * h > 6000000 ||
          w > h * 3 ||
          h > w * 3) {
        throw const FormatException();
      }
      final scale = math.min(1.0, 224 / math.max(w, h));
      final codec = await desc.instantiateCodec(
        targetWidth: (w * scale).round(),
        targetHeight: (h * scale).round(),
      );
      try {
        input = (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } finally {
      desc.dispose();
    }
  } finally {
    buffer.dispose();
  }

  Future<Uint8List> png(ui.Image im, Uint8List rgba, {bool cut = false}) async {
    final w = im.width, h = im.height;
    final box = markBounds(rgba, w, h);
    var ink = 0, light = 0, opaque = 0;
    for (var i = 0; i < rgba.length; i += 4) {
      final a = rgba[i + 3];
      if (a < 24) continue;
      ink++;
      if (a > 245) opaque++;
      if (rgba[i] + rgba[i + 1] + rgba[i + 2] > 2.72 * a) light++;
    }
    final reverse = !monochrome && light > ink * .95 && ink < w * h * .83;
    final tile =
        !cut &&
        opaque >= w * h * .88 &&
        box.width >= w * .96 &&
        box.height >= h * .96 &&
        (w - h).abs() <= w * .05;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    if (reverse) canvas.drawColor(const Color(0xff22252a), BlendMode.src);
    final scale = (tile ? 160 : 138) / math.max(box.width, box.height);
    canvas.translate(80, 80);
    canvas.scale(scale);
    canvas.translate(-box.center.dx, -box.center.dy);
    canvas.drawImage(
      im,
      Offset.zero,
      Paint()..filterQuality = FilterQuality.medium,
    );
    final picture = recorder.endRecording();
    final ui.Image thumb;
    try {
      thumb = await picture.toImage(160, 160);
    } finally {
      picture.dispose();
    }
    try {
      final data = await thumb.toByteData(format: ui.ImageByteFormat.png);
      if (data == null || data.lengthInBytes > 120000) {
        throw const FormatException();
      }
      return Uint8List.sublistView(data);
    } finally {
      thumb.dispose();
    }
  }

  try {
    final raw = await input.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (raw == null) throw const FormatException();
    final rgba = Uint8List.sublistView(raw);
    Uint8List? full;
    if (keepOriginal) full = await png(input, rgba);
    Uint8List? lifted;
    if (monochrome
        ? _liftMonoBadge(rgba)
        : liftMarkBorder(rgba, input.width, input.height)) {
      final c = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        rgba,
        input.width,
        input.height,
        ui.PixelFormat.rgba8888,
        c.complete,
      );
      final cut = await c.future;
      try {
        lifted = await png(cut, rgba, cut: true);
      } finally {
        cut.dispose();
      }
    }
    return (original: full ?? lifted ?? await png(input, rgba), lifted: lifted);
  } finally {
    input.dispose();
  }
}

extension _FindEmblems on _OverviewState {
  Future<String?> getMark({String query = '', bool reset = false}) =>
      surface<String>(
        (_) => _MarkPicker(this, query.split(' · ').first, reset),
        routeName: 'online-mark',
      );
}

typedef _FoundArt = ({String name, String via, MarkArt image});

class _MarkPicker extends StatefulWidget {
  const _MarkPicker(this.owner, this.query, this.reset);
  final bool reset;
  final String query;
  final _OverviewState owner;
  @override
  State<_MarkPicker> createState() => _MarkPickerState();
}

class _MarkPickerState extends State<_MarkPicker> {
  late final field = TextEditingController(text: widget.query);
  final results = <_FoundArt>[];
  MarkSource? source;
  MarkSearch? task;
  bool waiting = false, asking = false;
  String? status;
  _OverviewState get host => widget.owner;

  @override
  void initState() {
    super.initState();
    host.brandStore?.addListener(_cacheChanged);
  }

  void _cacheChanged() {
    if (mounted) setState(() {});
  }

  Future<void> photo() async {
    try {
      final image = await device.invokeMethod<String>('pickEmblem');
      if (mounted && image != null) Navigator.pop(context, image);
    } on PlatformException catch (e) {
      if (mounted) setState(() => status = e.message ?? '图片无法读取');
    } on MissingPluginException {
      if (mounted) setState(() => status = '无法打开相册');
    }
  }

  Iterable<_FoundArt> local() sync* {
    final q = field.text.trim().toLowerCase();
    final brand = brandForTitle(q);
    final seen = <Uint8List>[];
    bool unique(Uint8List bytes) {
      if (seen.any((item) => listEquals(item, bytes))) return false;
      seen.add(bytes);
      return true;
    }

    for (final item in [
      ...host.book.titleMarks.entries,
      for (final c in host.book.categories)
        if (c.emblem.isNotEmpty) MapEntry(c.name, c.emblem),
      for (final a in host.book.accounts)
        if (a.emblem.isNotEmpty) MapEntry(a.name, a.emblem),
    ]) {
      if (!item.key.toLowerCase().contains(q) &&
          (brand == null || brandForTitle(item.key) != brand)) {
        continue;
      }
      final bytes = base64Decode(item.value);
      if (!unique(bytes)) continue;
      yield (
        name: item.key,
        via: '我的图标',
        image: (original: bytes, lifted: null),
      );
    }
    final cache = host.brandStore;
    if (cache == null) return;
    for (final b in cache.cachedMatches(q)) {
      final data = cache.slot(b).value!;
      if (unique(data)) {
        yield (name: b.name, via: '已下载', image: (original: data, lifted: null));
      }
    }
  }

  @override
  void dispose() {
    host.brandStore?.removeListener(_cacheChanged);
    field.dispose();
    task?.cancel();
    super.dispose();
  }

  void clearResults() {
    task?.cancel();
    task = null;
    status = null;
    results.clear();
    waiting = false;
  }

  Future<void> search() async {
    final q = field.text.trim();
    if (q.isEmpty || asking) return;
    FocusScope.of(context).unfocus();
    if (!RegExp(r'^[a-zA-Z0-9\u3400-\u9fff _\-.+·：:！＆&（）()]+$').hasMatch(q) ||
        RegExp(r'\d{7,}').hasMatch(q) ||
        q.length > 64) {
      setState(() {
        clearResults();
        status = '请输入品牌名或域名，例如 alipay.com';
      });
      return;
    }
    asking = true;
    final ok = await host.allow(Online.icons);
    asking = false;
    if (!ok || !mounted || field.text.trim() != q) return;
    final job = MarkSearch(host.online);
    setState(() {
      clearResults();
      task = job;
      waiting = true;
    });
    try {
      await job.search(q, source, (hit) async {
        if (!mounted || task != job) return;
        final art = await prepareMark(
          hit.data,
          brand: hit.source == MarkSource.market,
        );
        if (!mounted || task != job || !host.online.enabled(Online.icons)) {
          return;
        }
        setState(
          () => results.insert(
            hit.source == MarkSource.market ? 0 : results.length,
            (name: hit.name, via: hit.source.title, image: art),
          ),
        );
      });
    } on ServiceFailure {
      /* user cancelled */
    }
    if (!mounted || task != job) return;
    setState(() {
      waiting = false;
      status = results.isNotEmpty
          ? null
          : source != null && !source!.directory && markSites(q).isEmpty
          ? '这个来源需要网站域名，试试 alipay.com'
          : job.replies == 0
          ? '暂时连不上图标源，换个来源或重试'
          : '没有找到图标，试试英文名或网站域名';
    });
  }

  Future<void> choose(_FoundArt item) async {
    final image = item.image;
    bool cut = image.lifted != null;
    final chosen = await host.serviceSheet<String>(
      (ctx) => StatefulBuilder(
        builder: (c, change) {
          final bytes = cut ? image.lifted! : image.original;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              host.serviceTitle(item.name),
              Text(item.via, style: type(13, color: c.secondary)),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 22),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final bg in [Colors.white, const Color(0xff25344b)])
                      Container(
                        height: 90,
                        width: 90,
                        margin: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                          color: bg,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: c.secondary.withValues(alpha: .18),
                          ),
                        ),
                        child: ClipOval(
                          child: Image.memory(bytes, gaplessPlayback: true),
                        ),
                      ),
                  ],
                ),
              ),
              if (image.lifted != null)
                _ServiceRow('去掉白底', () => change(() => cut = !cut), on: cut),
              const SizedBox(height: 6),
              _ReceiptAction(
                '使用图标',
                () => Navigator.pop(c, base64Encode(bytes)),
                key: const Key('use-mark'),
              ),
            ],
          );
        },
      ),
    );
    if (mounted && chosen != null) Navigator.pop(context, chosen);
  }

  Widget chip(String title, VoidCallback tap, {bool active = false}) => Padding(
    padding: const EdgeInsets.only(right: 7, bottom: 6),
    child: Semantics(
      button: true,
      selected: active,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: tap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            color: active ? context.text : context.surface,
          ),
          child: Text(
            title,
            style: type(
              13.5,
              weight: semibold,
              color: active ? context.surface : context.text,
            ),
          ),
        ),
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final ready = field.text.trim().isNotEmpty;
    final choices = <_FoundArt>[
      if (source == null) ...local().take(ready ? 12 : 6),
      ...results,
    ];
    return Scaffold(
      backgroundColor: context.sheet,
      body: SafeArea(
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
          children: [
            Row(
              children: [
                ActionIcon(
                  Icons.arrow_back_rounded,
                  '返回',
                  () => Navigator.pop(context),
                  fill: context.surface,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    context.uiLabel('选择图标'),
                    style: type(22, weight: strong),
                  ),
                ),
                if (widget.reset)
                  TextButton(
                    onPressed: () => Navigator.pop(context, ''),
                    child: Text(context.uiLabel('恢复默认')),
                  ),
                IconButton(
                  key: const Key('mark-photo'),
                  icon: const Icon(LucideIcons.image_plus),
                  tooltip: context.english ? 'Import photo' : '相册导入',
                  onPressed: photo,
                ),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('mark-query'),
                    controller: field,
                    autocorrect: false,
                    enableSuggestions: true,
                    enableIMEPersonalizedLearning: false,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => search(),
                    onChanged: (_) => setState(clearResults),
                    style: type(16, color: context.text),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: context.surface,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 15,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(17),
                        borderSide: BorderSide.none,
                      ),
                      hintText: context.uiLabel('品牌或域名'),
                      hintStyle: type(15, color: context.secondary),
                      suffixIcon: ready
                          ? IconButton(
                              icon: const Icon(Icons.cancel_rounded, size: 18),
                              tooltip: '清空',
                              onPressed: () {
                                field.clear();
                                setState(clearResults);
                              },
                            )
                          : null,
                    ),
                  ),
                ),
                TextButton(
                  key: const Key('mark-go'),
                  onPressed: ready && !waiting ? search : null,
                  child: Text(context.uiLabel('在线搜图')),
                ),
              ],
            ),
            const SizedBox(height: 14),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final s in <MarkSource?>[null, ...MarkSource.values])
                    chip(s?.title ?? context.uiLabel('全部来源'), () {
                      setState(() {
                        clearResults();
                        source = s;
                      });
                      if (ready) search();
                    }, active: source == s),
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (waiting) const LinearProgressIndicator(minHeight: 2),
            if (choices.isNotEmpty)
              LayoutBuilder(
                builder: (c, box) {
                  final width =
                      box.maxWidth /
                      (box.maxWidth /
                              (MediaQuery.textScalerOf(c).scale(13) > 19
                                  ? 145
                                  : 102))
                          .floor()
                          .clamp(1, 6);
                  return Wrap(
                    runSpacing: 10,
                    children: [
                      for (final item in choices)
                        Semantics(
                          button: true,
                          child: GestureDetector(
                            onTap: () => choose(item),
                            behavior: HitTestBehavior.opaque,
                            child: SizedBox(
                              width: width,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 7,
                                ),
                                child: Column(
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.all(5),
                                      child: BrandTile(
                                        item.image.preferred,
                                        58,
                                      ),
                                    ),
                                    const SizedBox(height: 7),
                                    Text(
                                      item.name,
                                      style: type(
                                        13,
                                        color: c.text,
                                        weight: semibold,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      context.uiLabel(item.via),
                                      style: type(11.5, color: c.secondary),
                                      textAlign: TextAlign.center,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            if (status != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  status!,
                  style: type(15, height: 1.45, color: context.secondary),
                ),
              ),
            if (results.isEmpty && !waiting) ...[
              const SizedBox(height: 16),
              if (host.brandStore case final cache?)
                _ServiceRow(
                  '浏览图标库',
                  () async {
                    final b = await host.browseBrands(cache, pick: true);
                    if (!mounted || b == null) return;
                    final data = cache.slot(b).value;
                    if (data != null) {
                      await choose((
                        name: b.name,
                        via: '品牌精选',
                        image: (original: data, lifted: null),
                      ));
                    } else {
                      field.text = b.name;
                      setState(() {
                        clearResults();
                        source = MarkSource.market;
                      });
                      await search();
                    }
                  },
                  icon: Icons.grid_view_rounded,
                  detail: '${commonBrands.length} 个品牌 · 可搜索简称',
                ),
              _brandControl(host),
              Text(
                '试试这些',
                style: type(14, weight: semibold, color: context.secondary),
              ),
              const SizedBox(height: 11),
              Wrap(
                children: [
                  for (final q in [
                    '支付宝',
                    '微信支付',
                    '招商银行',
                    '工商银行',
                    'PayPal',
                    'GitHub',
                    'Netflix',
                    'Steam',
                  ])
                    chip(q, () {
                      field.text = q;
                      setState(clearResults);
                      search();
                    }),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

extension _TitleMarks on _OverviewState {
  Widget titleMarkRow(String title) => _BillLine(
    '商户图标',
    '更换',
    icon: _BillIcon(title, 20, book: book),
    tap: () async {
      final current = book;
      final image = await getMark(
        query: title,
        reset: book.titleMarks.containsKey(title),
      );
      if (!mounted || image == null || !identical(current, book)) return;
      try {
        book.setTitleMark(title, image);
        mutate(() {});
      } on FormatException catch (e) {
        notice(e.message);
      }
    },
  );
}
