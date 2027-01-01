part of 'main.dart';

// Legacy downloads are seven 120 × 80 card illustrations. Unframe only
// these images, at cache load time, never during a card or scroll animation.
Future<Uint8List> _legacyNetworkArtwork(
  NetworkEmblem source,
  Uint8List data,
) async {
  const w = 120, h = 80;
  if (data.length < 57 ||
      ByteData.sublistView(data).getUint32(16) != w ||
      ByteData.sublistView(data).getUint32(20) != h) {
    return data;
  }
  final codec = await ui.instantiateImageCodec(data);
  late final Uint8List pixels;
  try {
    final image = (await codec.getNextFrame()).image;
    try {
      final raw = await image.toByteData();
      if (raw == null || raw.lengthInBytes != w * h * 4) return data;
      pixels = Uint8List.sublistView(raw);
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
  switch (source.network) {
    case CardNetwork.visa:
      // The single-colour wordmark has an open counter inside the A.
      // Recover that hole as well, or white-on-dark fills it solid.
      for (int i = 0; i < pixels.length; i += 4) {
        final a = ((pixels[i + 3] - pixels[i]) * 255 / 235).round().clamp(
          0,
          255,
        );
        pixels[i] = a * 20 ~/ 255;
        pixels[i + 1] = a * 52 ~/ 255;
        pixels[i + 2] = a * 203 ~/ 255;
        pixels[i + 3] = a;
      }
    case CardNetwork.amex:
      // White outline on a solid #0690ff field. Recover its coverage from
      // the red channel, including the antialiasing of the white letters.
      pixels.fillRange(0, w * 4 * 5, 0);
      pixels.fillRange(w * 4 * (h - 5), pixels.length, 0);
      for (int i = 0; i < pixels.length; i += 4) {
        final a = ((pixels[i] * 255 - pixels[i + 3] * 6) / 249).round().clamp(
          0,
          255,
        );
        pixels.fillRange(i, i + 4, a);
      }
    case CardNetwork.diners:
      // Keep the two-tone lozenge, not the outer blue gradient.
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final dx = math.max(0.0, (x + .5 - 60).abs() - 6.5), dy = y + .5 - 40;
          final t = unit(25.5 - math.sqrt(dx * dx + dy * dy));
          if (t == 1) continue;
          final i = 4 * (y * w + x);
          for (int c = i; c < i + 4; c++) {
            pixels[c] = (pixels[c] * t).round();
          }
        }
      }
    default:
      // Discover's orange card corner is separate from the wordmark.
      if (source.network == CardNetwork.discover) {
        pixels.fillRange(48 * w * 4, pixels.length, 0);
      }
      final original = source.network == CardNetwork.jcb
          ? Uint8List.fromList(pixels)
          : null;
      if (!liftMarkBorder(pixels, w, h)) return data;
      if (source.network == CardNetwork.discover) {
        // The cut-outs of D and R also show the card surface. Leave the
        // orange disc intact when removing the neutral matte.
        for (int i = 0; i < pixels.length; i += 4) {
          if ((pixels[i] - pixels[i + 2]).abs() > 6) continue;
          final a = ((pixels[i + 3] - pixels[i]) * 255 / 229).round().clamp(
            0,
            255,
          );
          pixels[i] = 26 * a ~/ 255;
          pixels[i + 1] = 25 * a ~/ 255;
          pixels[i + 2] = 24 * a ~/ 255;
          pixels[i + 3] = a;
        }
      }
      if (original != null) {
        // JCB's white lettering opens onto the edge of each coloured bar.
        // Preserve its centre wherever the bar continues above and below.
        for (int x = 0; x < w; x++) {
          if (pixels[(23 * w + x) * 4 + 3] < 127 ||
              pixels[(55 * w + x) * 4 + 3] < 127) {
            continue;
          }
          for (int y = 25; y < 55; y++) {
            final i = 4 * (y * w + x);
            pixels.setRange(i, i + 4, original, i);
          }
        }
      }
  }
  final bounds = markBounds(pixels, w, h);
  final result = Completer<ui.Image>();
  final offset = 4 * (bounds.top.toInt() * w + bounds.left.toInt());
  // Pack the crop into contiguous scanlines for all Android codecs.
  final width = bounds.width.toInt(), height = bounds.height.toInt();
  final crop = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    crop.setRange(
      y * width * 4,
      (y + 1) * width * 4,
      pixels,
      offset + y * w * 4,
    );
  }
  ui.decodeImageFromPixels(
    crop,
    width,
    height,
    ui.PixelFormat.rgba8888,
    result.complete,
  );
  final image = await result.future;
  try {
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    return png == null ? data : Uint8List.sublistView(png);
  } finally {
    image.dispose();
  }
}

/// Public images are optional. They never enter the ledger, backup or user art.
class BrandCache extends ChangeNotifier {
  BrandCache(
    this.prefs,
    this.location,
    this.wifi, {
    this.fetch,
    this.catalog = commonBrands,
  });
  final Json prefs;
  final Future<Directory?> Function() location;
  final Future<bool> Function() wifi;
  final Future<Uint8List> Function(Brand brand)? fetch;
  final List<Brand> catalog;
  final _directory = <String, DirectoryBrand>{};
  final _shopIcons = <String, Brand?>{};
  final _wanted = <Brand>{};
  Brand? shortcut(String title) => _shopIcons[title];
  bool hasShortcut(String title) => _shopIcons.containsKey(title);

  // Resolve once on book open and explicit edits, never from keystrokes.
  // Reuse the regular queue, Wi-Fi checks, disk storage and cancellation.
  void includeShops(LedgerBook book) {
    if (closed) return;
    final previous = Set.of(_wanted);
    _shopIcons.clear();
    _wanted.clear();
    for (final name in book.shops.names.toSet()) {
      if (book.titleMarks.containsKey(name)) continue;
      Brand? icon = brandForTitle(name);
      if (icon == null) {
        final key = DirectoryBrand.keyFor(name);
        if (key != null) {
          icon = _directory[key];
          if (icon == null && _directory.length < 512) {
            icon = _directory[key] = DirectoryBrand.forName(name)!;
          }
        }
      }
      _shopIcons[name] = icon;
      if (icon != null) _wanted.add(icon);
    }
    for (final b in previous.difference(_wanted)) {
      if (b is DirectoryBrand) {
        _seen.remove(b);
        _pending.remove(b);
      }
    }
    for (final b in _wanted.difference(previous)) {
      request(b, retry: true);
    }
  }

  // Inspect loaded slots only. Typing never creates a network request.
  Iterable<Brand> cachedMatches(String input) sync* {
    final q = input.trim();
    final candidates = q.isEmpty
        ? _registered
        : <Brand>{
            ?brandForTitle(q),
            ...findBrands(q),
            for (final b in _directory.values)
              if (b.name.toLowerCase().contains(q.toLowerCase())) b,
          };
    for (final b in candidates) {
      if (slots[b.id]?.value != null) yield b;
    }
  }

  Iterable<Brand> get _registered sync* {
    yield* catalog;
    yield* _directory.values;
  }

  final slots = <String, ValueNotifier<Uint8List?>>{};
  ValueNotifier<Uint8List?> slot(Brand brand) =>
      slots.putIfAbsent(brand.id, () => ValueNotifier(null));
  final _pending = <Brand>{};
  final _seen = <Brand>{};
  final _attempted = <Brand>{};
  bool _scheduled = false;
  bool get all => prefs['brandAll'] == true;

  // Coalesce visible requests after build. The same queue is drained while
  // the initial download is running, ahead of background prefetches.
  void request(Brand b, {bool retry = false}) {
    if (!enabled ||
        clearing ||
        closed ||
        slot(b).value != null ||
        !(b is DirectoryBrand ? _wanted.contains(b) : catalog.contains(b))) {
      return;
    }
    _seen.add(b);
    if (retry) _attempted.remove(b);
    if (_attempted.contains(b) || !_pending.add(b) || running || _scheduled) {
      return;
    }
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      if (!closed && enabled && _pending.isNotEmpty) unawaited(start());
    });
  }

  void setAll(bool value) {
    prefs['brandAll'] = value;
    pause();
    if (enabled) unawaited(start(force: true));
  }

  int get count => slots.values.where((v) => v.value != null).length;
  bool get enabled => prefs['autoBrand'] == true;
  bool get wifiOnly => prefs['brandWifi'] != false;
  bool running = false, waiting = false, closed = false, clearing = false;
  int _version = 0;
  DateTime? _last;
  MarkSearch? _job;
  Future<void> _tail = Future.value();
  static bool _validCache(
    Brand brand,
    Uint8List bytes, {
    required bool upgrading,
  }) {
    if (bytes.length < 57) return false;
    final header = ByteData.sublistView(bytes);
    if (header.getUint32(0) != 0x89504e47) return false;
    final w = header.getUint32(16), h = header.getUint32(20);
    if (brand is! NetworkEmblem) return w == 160 && h == 160;
    return upgrading
        ? w == 120 && h == 80
        : NetworkArtwork.validSize(brand, w, h);
  }

  File _v2(Directory dir, Brand brand) =>
      File('${dir.path}${Platform.pathSeparator}${brand.id}.v2.png');
  File _ordinary(Directory dir, Brand brand) => brand.reviewed.isEmpty
      ? _v2(dir, brand)
      : File('${dir.path}${Platform.pathSeparator}${brand.id}.v3.png');
  File file(Directory dir, Brand brand) => brand is NetworkEmblem
      ? File('${dir.path}${Platform.pathSeparator}${brand.id}.v5.png')
      : brand.perfectPackage == null
      ? _ordinary(dir, brand)
      : File('${dir.path}${Platform.pathSeparator}${brand.id}.v4.png');
  Iterable<File> _older(Directory dir, Brand brand) sync* {
    if (brand is NetworkEmblem ||
        (brand.perfectPackage != null && brand.reviewed.isNotEmpty)) {
      yield _ordinary(dir, brand);
    }
    if (brand.perfectPackage != null || brand.reviewed.isNotEmpty) {
      yield _v2(dir, brand);
    }
  }

  File _legacy(Directory dir, Brand brand) =>
      File('${dir.path}${Platform.pathSeparator}${brand.id}.png');
  void _notify() {
    if (!closed) notifyListeners();
  }

  bool _current(int v) => !closed && _version == v;
  void pause() {
    ++_version;
    _attempted.clear();
    _last = null;
    _job?.cancel();
    _job = null;
    running = false;
    waiting = false;
    _notify();
  }

  void setEnabled(bool on, {bool? wifiOnly}) {
    if (wifiOnly != null) prefs['brandWifi'] = wifiOnly;
    prefs['autoBrand'] = on;
    if (!on) {
      _pending.clear();
      _seen.clear();
    }
    pause();
    if (on) unawaited(start(force: true));
  }

  void wifiChanged(bool connected) {
    if (closed || clearing || !enabled || !wifiOnly) return;
    if (connected) {
      if (waiting) {
        pause();
        unawaited(start(force: true));
      }
    } else if (running && _job != null) {
      // Cancel in-flight requests as well as stopping the next dequeue.
      pause();
      waiting = true;
      _notify();
    }
  }

  void onlyWifi(bool on) {
    prefs['brandWifi'] = on;
    pause();
    if (enabled) unawaited(start(force: true));
  }

  Future<void> clear() {
    setEnabled(false);
    clearing = true;
    _notify();
    return _tail = _tail.then((_) async {
      try {
        final dir = await location();
        if (dir != null && await dir.exists()) {
          // Include orphaned public files from previously removed shortcuts.
          final pattern = RegExp(
            r'^directory-[a-f0-9]{64}\.v2\.png(?:\.tmp)?$',
          );
          await for (final item in dir.list(followLinks: false)) {
            if (closed) return;
            if (item is File && pattern.hasMatch(item.uri.pathSegments.last)) {
              try {
                await item.delete();
              } on FileSystemException {
                /* evicted */
              }
            }
          }
        }
        for (final b in _registered.toList()) {
          if (closed) return;
          slot(b).value = null;
          if (dir == null) continue;
          for (final f in [
            file(dir, b),
            File('${file(dir, b).path}.tmp'),
            for (final old in _older(dir, b)) ...[old, File('${old.path}.tmp')],
            _legacy(dir, b),
            File('${_legacy(dir, b).path}.tmp'),
          ]) {
            try {
              if (await f.exists()) await f.delete();
            } on FileSystemException {
              /* cache may have been evicted */
            }
          }
        }
        _last = null;
      } finally {
        clearing = false;
        _notify();
      }
    });
  }

  Future<void> start({bool force = false, bool refresh = false}) {
    if (closed || clearing || running) return _tail;
    final v = _version;
    running = true;
    waiting = false;
    _notify();
    return _tail = _tail.then((_) async {
      try {
        if (!_current(v)) return;
        final dir = await location();
        if (dir == null || !_current(v)) return;
        final missing = <Brand>[];
        final prefetch =
            force ||
            refresh ||
            _last == null ||
            DateTime.now().difference(_last!) >= const Duration(hours: 4);
        if (prefetch) _attempted.clear();
        final existing = <String>{};
        if (prefetch && await dir.exists()) {
          await for (final entity in dir.list(followLinks: false)) {
            if (!_current(v)) return;
            if (entity is File) existing.add(entity.path);
          }
        }
        for (final brand in prefetch ? _registered.toList() : const <Brand>[]) {
          if (!_current(v)) return;
          final cell = slot(brand);
          final desired = file(dir, brand);
          final upgrading =
              (brand.perfectPackage != null || brand.reviewed.isNotEmpty) &&
              !existing.contains(desired.path);
          // Keep a v3 reviewed image or v2 store image visible while offline.
          final f = upgrading
              ? _older(dir, brand).firstWhere(
                  (old) => existing.contains(old.path),
                  orElse: () => _v2(dir, brand),
                )
              : desired;
          try {
            // Upgrade auto-downloaded images only. Preserve original photos
            // and manual selections in the ledger exactly as they were saved.
            if (cell.value == null && !existing.contains(f.path)) {
              final legacy = _legacy(dir, brand);
              if (existing.contains(legacy.path) &&
                  await legacy.length() <= 120000) {
                try {
                  final adjusted = await prepareMark(
                    await legacy.readAsBytes(),
                    brand: true,
                    monochrome: _monoBrands.contains(brand.id),
                    keepOriginal: false,
                  );
                  if (!_current(v)) return;
                  final tmp = File('${f.path}.tmp');
                  await tmp.writeAsBytes(adjusted.preferred);
                  if (!_current(v)) return;
                  await tmp.rename(f.path);
                  if (!_current(v)) return;
                  cell.value = adjusted.preferred;
                  await legacy.delete();
                } catch (_) {
                  /* Remain eligible for a new download. */
                }
              }
            }
            if (cell.value == null &&
                existing.contains(f.path) &&
                await f.length() <= 120000) {
              final data = await f.readAsBytes();
              if (!_current(v)) return;
              if (_validCache(brand, data, upgrading: upgrading)) {
                if (brand is NetworkEmblem && upgrading) {
                  try {
                    final logo = await _legacyNetworkArtwork(brand, data);
                    if (!_current(v)) return;
                    cell.value = logo;
                  } on Exception {
                    // A damaged cache file must not block unrelated brands.
                  }
                } else if (brand.id == 'x') {
                  // Older installations cached X as a white letter on a dark disc.
                  try {
                    final mask = await prepareMark(
                      data,
                      monochrome: true,
                      keepOriginal: false,
                    );
                    if (!_current(v)) return;
                    cell.value = mask.preferred;
                  } on Exception {
                    // Ignore damaged artwork and allow the usual download retry.
                  }
                } else {
                  cell.value = data;
                }
              }
            }
          } on FileSystemException {
            /* missing or evicted */
          }
          if (cell.value != null) _pending.remove(brand);
          if (prefetch &&
              (_wanted.contains(brand) ||
                  (all && brand is! DirectoryBrand) ||
                  initialBrands.contains(brand) ||
                  featuredBrands.contains(brand) ||
                  _seen.contains(brand) ||
                  ((upgrading || refresh) && cell.value != null)) &&
              (cell.value == null || refresh || upgrading)) {
            missing.add(brand);
          }
        }
        if ((missing.isEmpty && _pending.isEmpty) || !_current(v) || !enabled) {
          return;
        }
        await dir.create(recursive: true);
        if (!_current(v)) return;
        final job = MarkSearch(OnlineServices({Online.icons.key: true}));
        _job = job;
        var next = 0;
        Future<void> drain() async {
          while (_current(v) &&
              enabled &&
              (_pending.isNotEmpty || next < missing.length)) {
            if (wifiOnly && !await wifi()) {
              if (_current(v)) {
                waiting = true;
                _last = null;
              }
              return;
            }
            if (!_current(v) || waiting) return;
            if (_pending.isEmpty && next >= missing.length) return;
            final brand = _pending.isEmpty ? missing[next++] : _pending.first;
            _pending.remove(brand);
            if (brand is DirectoryBrand && !_wanted.contains(brand)) continue;
            if (!_attempted.add(brand)) continue;
            try {
              final Uint8List data;
              var f = file(dir, brand);
              if (brand is NetworkEmblem) {
                final bytes = fetch != null
                    ? await fetch!(brand)
                    : await job.networkVector(brand);
                if (!_current(v)) return;
                if (bytes != null &&
                    !_validCache(brand, bytes, upgrading: true)) {
                  data = await NetworkArtwork.render(brand, bytes);
                } else {
                  // A failed refresh never replaces a good cached mark.
                  if (slot(brand).value != null) continue;
                  f = _ordinary(dir, brand);
                  data = bytes ?? await job.brandBytes(brand);
                  if (!_validCache(brand, data, upgrading: true)) continue;
                }
              } else if (fetch != null) {
                data = await fetch!(brand);
              } else if (brand is DirectoryBrand) {
                final bytes = await job.directoryIcon(brand);
                if (!_current(v) || !_wanted.contains(brand)) continue;
                data = (await prepareMark(
                  bytes,
                  brand: true,
                  keepOriginal: false,
                )).preferred;
              } else {
                final result = await job.loadBrand(
                  brand,
                  refresh: refresh,
                  allowFallback: slot(brand).value == null,
                );
                if (!_current(v)) return;
                // A fallback is still eligible for an upgrade on the next run.
                if (!result.perfect) f = _ordinary(dir, brand);
                data = (await prepareMark(
                  result.data,
                  brand: true,
                  monochrome: _monoBrands.contains(brand.id),
                  keepOriginal: false,
                )).preferred;
              }
              if (!_current(v)) return;
              final display =
                  brand is NetworkEmblem && f.path == _ordinary(dir, brand).path
                  ? await _legacyNetworkArtwork(brand, data)
                  : data;
              if (!_current(v)) return;
              final tmp = File('${f.path}.tmp');
              await tmp.writeAsBytes(data, flush: true);
              if (!_current(v)) return;
              await tmp.rename(f.path);
              if (!_current(v)) return;
              slot(brand).value = display;
              _notify();
              for (final old in _older(dir, brand)) {
                if (old.path != f.path && await old.exists()) {
                  await old.delete();
                }
              }
            } catch (_) {
              /* Retain the last verified copy and isolate source failures. */
            }
            await Future<void>.delayed(const Duration(milliseconds: 80));
          }
        }

        await Future.wait([drain(), drain()]);
        if (_current(v) && !waiting && prefetch) _last = DateTime.now();
      } catch (_) {
        /* Unavailable cache or transport leaves built-in icons usable. */
      } finally {
        if (_current(v)) {
          _job = null;
          running = false;
          _notify();
        }
      }
    });
  }

  @override
  void dispose() {
    closed = true;
    pause();
    for (final s in slots.values) {
      s.dispose();
    }
    super.dispose();
  }
}

// Use only unambiguous offer labels. Several operators share one plan name.
final _planBrand = () {
  final offers = <String, Brand?>{};
  for (final group in _catalogOffers.entries) {
    for (final plan in group.value) {
      final key = plan.$1.trim().toLowerCase();
      if (key == '宽带' || key == '话费套餐') continue;
      offers[key] = offers.containsKey(key) ? null : matchBrand(group.key);
    }
  }
  return offers;
}();

Brand? brandForTitle(String title) {
  final key = title.split(' · ').first.trim();
  final match = matchBrand(key) ?? matchShopBranch(key);
  if (match != null) return match;
  final offer = _planBrand[key.toLowerCase()];
  if (offer != null) return offer;
  final game = _membershipSources[key];
  if (game != null) return matchBrand(game);
  return null;
}

// Fixed public IDs, independent of the user's own records and activity.
final initialBrands = <Brand>{
  ...starterBrands,
  ...networkEmblems,
  for (final name in const [
    '天猫',
    '美团外卖',
    '大众点评',
    '苏宁易购',
    '快手',
    'Telegram',
    'X',
    'Firecrawl',
    'Cloudflare',
    'iCloud',
    '1Password',
    'Raycast',
    'Duolingo',
    'App Store',
    'Plasma',
    '盒马',
    '饿了么',
    '永辉超市',
    '山姆会员商店',
    'Manner',
    '海底捞',
    '浦发银行',
    '兴业银行',
    '光大银行',
    '民生银行',
    '广发银行',
    '微众银行',
    '网商银行',
    '汇丰银行',
    'Wise',
    '欧易',
    'Visa',
    'Mastercard',
    '美国运通',
    'JCB',
    'Google Pay',
  ])
    matchBrand(name)!,
};

// Typeset initials, not third-party art. Preserve the identity of common
// merchants until a verified image is available, including on a first offline run.
const _localBadges = <String, (String, int)>{
  '沙县小吃': ('沙', 0xffbe3727),
  '茶百道': ('茶', 0xff2461b7),
  '古茗': ('茗', 0xff3f6446),
  '沪上阿姨': ('沪', 0xffc65e45),
  '罗森': ('罗', 0xff2465b9),
  '塔斯汀': ('塔', 0xffc04330),
  'YouTube': ('YT', 0xffd52825),
  'Cloudflare': ('CF', 0xffd57922),
  'iCloud+': ('iC', 0xff367cc7),
  'Claude': ('Cl', 0xffc76e48),
  'ChatGPT': ('GP', 0xff202524),
  'Telegram': ('TG', 0xff249adc),
  'Copilot': ('Co', 0xff342f4d),
  'Spotify': ('Sp', 0xff128148),
  'Gemini': ('G', 0xff5068dc),
  '1Password': ('1P', 0xff326cce),
  'Firecrawl': ('Fc', 0xffdd6428),
  'Raycast': ('R', 0xffd34245),
  'X': ('X', 0xff191919),
  'Duolingo': ('Du', 0xff549b29),
  'Plasma': ('P', 0xff333649),
  'App Store': ('A', 0xff2c88dc),
  '网易云音乐': ('云', 0xffd4343e),
  '哔哩哔哩': ('B', 0xffdc6890),
  '中国移动': ('移', 0xff2181ba),
  '中国电信': ('电', 0xff305bc3),
  '支付宝': ('支', 0xff1876e9),
  '微信': ('微', 0xff159457),
  '大众点评': ('评', 0xffdd7033),
  '肯德基': ('K', 0xffbb2532),
  '必胜客': ('必', 0xffc33539),
  '便利蜂': ('蜂', 0xff236bbd),
  '瑞幸': ('瑞', 0xff2543a8),
  '麦当劳': ('M', 0xffc52d36),
  '美团': ('美', 0xffdb881b),
  '京东': ('京', 0xffcf2d2c),
  '瑞幸咖啡': ('瑞', 0xff2543a8),
  '滴滴出行': ('滴', 0xffdf7021),
  '淘宝闪购': ('闪', 0xffe55a24),
  '盒马': ('盒', 0xff1883b7),
  '淘宝': ('淘', 0xffde5919),
  '山姆会员商店': ('S', 0xff225399),
  '星巴克': ('星', 0xff11694e),
  '永辉线上超市': ('永', 0xffce3735),
  '海底捞': ('捞', 0xffca342b),
  'Manner': ('Ma', 0xff343536),
};

Widget? _localBadge(
  BuildContext context,
  String name,
  double size, {
  bool initial = false,
}) {
  final badge =
      _localBadges[name] ??
      (initial && name.trim().isNotEmpty && !_everydayGlyphs.containsKey(name)
          ? (
              name.trim().characters.first.toUpperCase(),
              const [
                0xff426bb4,
                0xff3b8379,
                0xff995b49,
                0xff7559a4,
                0xff336c8c,
              ][name.runes.first % 5],
            )
          : null);
  if (badge == null) return null;
  final mono = name == 'X' || name == 'Copilot';
  final reverse = mono && context.dark;
  return _MarkShadow(
    size,
    child: ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: reverse
              ? Colors.white
              : mono
              ? _markBlack
              : Color(badge.$2),
          borderRadius: BorderRadius.circular(size * 0.24),
        ),
        child: Text(
          badge.$1,
          textScaler: TextScaler.noScaling,
          style: type(
            size * (badge.$1.length > 1 ? 0.39 : 0.52),
            height: 1,
            weight: FontWeight.w800,
            color: reverse ? _markBlack : Colors.white,
          ),
        ),
      ),
    ),
  );
}

const _monoBrands = {
  'x',
  'apple',
  'github',
  'github-copilot',
  'web-cursor',
  'web-manus',
  'vercel',
};

const _markBlack = Color(0xff121316);

// The opaque surface sits behind the PNG: full-bleed art covers it, while
// transparent pixels reveal the same plate on lists, receipts and the picker.
class BrandTile extends StatelessWidget {
  BrandTile(Uint8List bytes, this.size, {this.brand, this.fallback, super.key})
    : image = MemoryImage(bytes);
  BrandTile.stored(String encoded, this.size, {super.key})
    : image = _BookImage(encoded),
      brand = null,
      fallback = null;
  final ImageProvider image;
  final double size;
  final Brand? brand;
  final Widget? fallback;

  @override
  Widget build(BuildContext context) {
    final mono = _monoBrands.contains(brand?.id);
    final blackPlate = mono && !context.dark;
    return _MarkShadow(
      size,
      child: Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: blackPlate ? _markBlack : Colors.white,
          borderRadius: BorderRadius.circular(size * .24),
        ),
        child: Image(
          image: image,
          fit: BoxFit.cover,
          color: mono ? (blackPlate ? Colors.white : _markBlack) : null,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => fallback != null
              ? _EmbeddedMark(child: fallback!)
              : Icon(
                  Icons.storefront_outlined,
                  size: size * .55,
                  color: blackPlate ? Colors.white : _markBlack,
                ),
        ),
      ),
    );
  }
}

BrandCache? _cacheOf(BuildContext ctx) =>
    ctx.dependOnInheritedWidgetOfExactType<_Design>()?.brands;
Widget? autoMark(BuildContext ctx, String name, double size, Widget fallback) {
  final cache = _cacheOf(ctx);
  final brand = cache?.shortcut(name) ?? brandForTitle(name);
  final custom = cache?.hasShortcut(name) ?? false;
  final showInitial = custom || starterShopCategories.containsKey(name);
  if (brand == null) return _localBadge(ctx, name, size, initial: custom);
  if (cache == null) {
    return _localBadge(ctx, brand.name, size, initial: showInitial);
  }
  cache.request(brand);
  return ValueListenableBuilder<Uint8List?>(
    valueListenable: cache.slot(brand),
    child: fallback,
    builder: (context, bytes, child) {
      if (bytes == null) {
        return _localBadge(
              context,
              brand is DirectoryBrand ? name : brand.name,
              size,
              initial: showInitial,
            ) ??
            child!;
      }
      return BrandTile(bytes, size, brand: brand, fallback: child);
    },
  );
}

extension _BrandSettings on _OverviewState {
  BrandCache? get brandStore => widget.brands;
  Future<void> offerBrands({bool? startWifiOnly}) async {
    final cache = brandStore;
    if (cache == null || cache.enabled) return;
    var wifiOnly = startWifiOnly ?? cache.wifiOnly;
    final yes = await panel<bool>(
      '联网下载品牌图标？',
      (ctx) => StatefulBuilder(
        builder: (c, update) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '未下载时显示首字或简图。下载后可离线使用。',
              style: type(15, color: c.secondary, height: 1.5),
            ),
            _ServiceRow(
              '仅用 Wi-Fi 下载',
              () => update(() => wifiOnly = !wifiOnly),
              on: wifiOnly,
              detail: wifiOnly ? '' : '会使用移动数据',
            ),
            Text(
              '只下载图标，不上传账目。',
              style: type(14, color: c.secondary, height: 1.4),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: _Button('暂不开启', () => Navigator.pop(c), fill: true),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _Button(
                    '开启',
                    () => Navigator.pop(c, true),
                    fill: true,
                    primary: true,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    prefs['brandAsked'] = true;
    if (yes == true) {
      cache.setEnabled(true, wifiOnly: wifiOnly);
    }
    change(() {});
    await persist(settingsOnly: true);
  }

  Future<Brand?> browseBrands(
    BrandCache cache, {
    bool pick = false,
    String initial = '',
  }) {
    var query = initial;
    return serviceSheet<Brand>(
      (ctx) => StatefulBuilder(
        builder: (c, update) {
          final list = findBrands(query);
          return SizedBox(
            height: MediaQuery.sizeOf(c).height * .64,
            child: Column(
              children: [
                serviceTitle('品牌图标库'),
                TextFormField(
                  initialValue: initial,
                  key: const Key('brand-query'),
                  autocorrect: false,
                  enableIMEPersonalizedLearning: false,
                  hintLocales: c.writingLocales,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search_rounded),
                    hintText: '搜索品牌、简称或英文名',
                    suffixText: '${list.length} 个',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                  onChanged: (s) => update(() => query = s),
                ),
                const SizedBox(height: 10),
                if (list.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(22),
                    child: Text(
                      '图库里没有匹配的品牌，可在在线搜图中查找。',
                      style: type(14, color: c.secondary),
                    ),
                  ),
                Expanded(
                  child: GridView.builder(
                    key: ValueKey(query),
                    primary: false,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: MediaQuery.sizeOf(c).width < 355 ? 3 : 4,
                      mainAxisExtent:
                          76 + MediaQuery.textScalerOf(c).scale(13) * 2,
                      crossAxisSpacing: 4,
                    ),
                    itemCount: list.length,
                    itemBuilder: (ctx, i) {
                      final b = list[i];
                      if (cache.enabled) cache.request(b);
                      return ValueListenableBuilder<Uint8List?>(
                        valueListenable: cache.slot(b),
                        builder: (c, bytes, _) => Semantics(
                          button: true,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              if (pick) {
                                Navigator.of(c).pop(b);
                                return;
                              }
                              if (bytes == null && cache.enabled) {
                                cache.request(b, retry: true);
                              }
                            },
                            child: Column(
                              children: [
                                const SizedBox(height: 8),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(13),
                                  child: bytes == null
                                      ? Container(
                                          width: 45,
                                          height: 45,
                                          color: c.text.withValues(alpha: .055),
                                          child: Icon(
                                            Icons.cloud_download_outlined,
                                            color: c.secondary,
                                            size: 21,
                                          ),
                                        )
                                      : BrandTile(bytes, 45, brand: b),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  b.name,
                                  maxLines: 2,
                                  textAlign: TextAlign.center,
                                  overflow: TextOverflow.ellipsis,
                                  style: type(12.5, color: c.text),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                Text(
                  pick
                      ? '点选图标 · 已缓存的图标可离线使用'
                      : cache.enabled
                      ? '浏览时自动加载 · 点云朵重试'
                      : '已关闭自动下载',
                  style: type(12.5, color: c.secondary),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> manageBrands() async {
    final cache = brandStore;
    if (cache == null) return;
    void save() {
      change(() {});
      unawaited(persist(settingsOnly: true));
    }

    await serviceSheet<void>(
      (ctx) => ListenableBuilder(
        listenable: cache,
        builder: (ctx, _) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            serviceTitle('常用品牌图标'),
            Text(brandProgress(cache), style: type(13, color: ctx.secondary)),
            _ServiceRow('自动匹配', () {
              cache.setEnabled(!cache.enabled, wifiOnly: cache.wifiOnly);
              save();
            }, on: cache.enabled),
            _ServiceRow(
              '仅用 Wi-Fi 下载',
              cache.enabled
                  ? () {
                      cache.onlyWifi(!cache.wifiOnly);
                      save();
                    }
                  : null,
              on: cache.wifiOnly,
            ),
            _ServiceRow(
              '浏览图标库',
              () => browseBrands(cache),
              icon: Icons.grid_view_rounded,
              detail: '共 ${commonBrands.length} 个品牌 · 支持名称和简称',
            ),
            _ServiceRow(
              '缓存全部图标',
              cache.enabled
                  ? () {
                      cache.setAll(!cache.all);
                      save();
                    }
                  : null,
              on: cache.all,
              detail: '关闭时只预载常用图标，其余按需下载',
            ),
            _ServiceRow(
              '更新图标',
              cache.enabled && !cache.running
                  ? () => cache.start(force: true, refresh: true)
                  : null,
              icon: Icons.refresh_rounded,
              busy: cache.running,
            ),
            _ServiceRow(
              '清除图标缓存',
              cache.clearing
                  ? null
                  : () async {
                      if (!await confirmAction(
                            '清除缓存并停用自动匹配？',
                            '个人选图和账目会保留。',
                            action: '清除',
                          ) ||
                          !mounted) {
                        return;
                      }
                      await cache.clear();
                      if (mounted) save();
                    },
              icon: Icons.delete_outline_rounded,
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final b
                    in commonBrands
                        .where((e) => cache.slot(e).value != null)
                        .take(12))
                  Tooltip(
                    message: b.name,
                    child: BrandTile(cache.slot(b).value!, 36, brand: b),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String brandProgress(BrandCache c) =>
    '${c.clearing
        ? "清理中"
        : c.waiting
        ? "等待 Wi-Fi"
        : c.running
        ? "下载中"
        : c.enabled
        ? "已开启"
        : "未开启"} · 已缓存 ${c.count} 个';
Widget _brandControl(_OverviewState host) {
  final cache = host.brandStore;
  if (cache == null) return const SizedBox.shrink();
  return ListenableBuilder(
    listenable: cache,
    builder: (ctx, _) => _ServiceRow(
      '常用品牌图标',
      cache.enabled || cache.count > 0 ? host.manageBrands : host.offerBrands,
      key: const Key('brand-auto'),
      icon: Icons.auto_awesome_outlined,
      detail: cache.enabled || cache.count > 0 ? brandProgress(cache) : '需联网下载',
    ),
  );
}
