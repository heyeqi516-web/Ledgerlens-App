import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/network_artwork.dart';
import 'package:ledger/main.dart'
    show BrandCache, Ledger, Overview, device, initialBrands;
import 'package:ledger/services.dart' show commonBrands, networkEmblems;
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;
import 'pass_test.dart' show bookOf, png, showAndTap;
import 'posting_test.dart' show tap;

const _expected = {
  CardNetwork.unionPay: 'unionpay',
  CardNetwork.visa: 'visa',
  CardNetwork.mastercard: 'mastercard',
  CardNetwork.amex: 'american-express',
  CardNetwork.jcb: 'jcb',
  CardNetwork.discover: 'discover',
  CardNetwork.diners: 'diners',
};

Finder _key(String id) => find.byKey(Key(id));
Finder _mark(CardNetwork network) => _key('card-mark-${network.name}');
Finder _inside(Finder parent, Finder child) =>
    find.descendant(of: parent, matching: child);

// Unique, solid 3:2 swatches; no real brands, files or network access.
Future<Uint8List> _swatch(int i) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(Color(0xff002244 + i * 0x180900), BlendMode.src);
  final picture = recorder.endRecording();
  final image = await picture.toImage(12, 8);
  picture.dispose();
  final encoded = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return encoded!.buffer.asUint8List();
}

void _checkImage(
  WidgetTester t,
  Finder root,
  CardNetwork network,
  Uint8List expected,
) {
  final mark = _inside(root, _mark(network));
  expect(mark, findsOneWidget, reason: network.label);
  final image = t.widget<Image>(mark);
  expect((image.image as MemoryImage).bytes, same(expected));
  expect(image.fit, BoxFit.contain);
  expect(t.getSize(mark).width, greaterThanOrEqualTo(50));
  expect(t.getSize(mark).height, greaterThanOrEqualTo(30));
  // An Image with errorBuilder can remain mounted despite a failed decode.
  final raw = t.widget<RawImage>(_inside(mark, find.byType(RawImage)));
  expect((raw.image?.width, raw.image?.height), (12, 8));
}

void main() {
  test('seven distinct payment network marks are registered independently of bank icons', () {
    expect(
      _expected.keys,
      unorderedEquals(CardNetwork.values.where((v) => v != CardNetwork.none)),
    );
    expect(
      networkEmblems.map((e) => e.network),
      unorderedEquals(_expected.keys),
    );
    expect(networkEmblems.map((e) => e.digest).toSet(), hasLength(7));
    for (final mark in networkEmblems) {
      expect(mark.file, _expected[mark.network]);
      expect(mark.id, 'network-${mark.file}');
      expect(commonBrands.where((b) => b.id == mark.id).single, same(mark));
      expect(initialBrands, contains(mark));
      expect(mark.reviewed, isNotEmpty);
      expect(mark.vectorDigest, matches(RegExp(r'^[a-f0-9]{64}$')));
      expect(mark.vectorSources, hasLength(2));
      for (final uri in mark.vectorSources) {
        expect(uri.scheme, 'https');
        expect(uri.pathSegments.last, '${mark.vectorFile}.svg');
      }
      expect(
        mark.acceptsVector(Uint8List.fromList(utf8.encode('<svg/>'))),
        isFalse,
      );
      for (final (url, digest) in mark.reviewed) {
        expect(Uri.parse(url).pathSegments.last, '${mark.file}.png');
        expect(digest, mark.digest);
      }
    }
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  test('network artwork keeps internal white and loads the original 3:2 cache offline', () async {
    final dir = await Directory.systemTemp.createTemp('ledger-networks-');
    addTearDown(() => dir.delete(recursive: true));
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..drawColor(Colors.white, BlendMode.src)
      ..drawCircle(
        const Offset(60, 40),
        26,
        Paint()..color = const Color(0xff244979),
      )
      ..drawCircle(const Offset(60, 40), 9, Paint()..color = Colors.white);
    final picture = recorder.endRecording();
    final frame = await picture.toImage(120, 80);
    picture.dispose();
    final png = await frame.toByteData(format: ui.ImageByteFormat.png);
    frame.dispose();
    final bytes = Uint8List.sublistView(png!);
    final mark = networkEmblems.first;
    int requests = 0;
    BrandCache open(bool online) => BrandCache(
      {'autoBrand': online},
      () async => dir,
      () async => true,
      catalog: [mark],
      fetch: (_) async {
        requests++;
        return bytes;
      },
    );
    final fresh = open(true);
    await fresh.start();
    final processed = fresh.slot(mark).value!;
    final legacy = File('${dir.path}/${mark.id}.v3.png');
    expect(await legacy.readAsBytes(), bytes);
    expect(await fresh.file(dir, mark).exists(), isFalse);
    fresh.dispose();
    final existing = open(false);
    await existing.start();
    expect(requests, 1);
    expect(existing.slot(mark).value, processed);
    existing.dispose();
    final decoder = await ui.instantiateImageCodec(processed);
    final image = (await decoder.getNextFrame()).image;
    decoder.dispose();
    expect(image.width, inInclusiveRange(50, 54));
    expect(image.height, inInclusiveRange(50, 54));
    final rgba = await image.toByteData();
    final center = 4 * ((image.height ~/ 2) * image.width + image.width ~/ 2);
    image.dispose();
    expect(rgba!.getUint8(3), 0);
    expect(rgba.getUint32(center), 0xffffffff);
  });

  test('unverified vectors cannot replace an offline network mark', () async {
    final dir = await Directory.systemTemp.createTemp('ledger-vector-');
    addTearDown(() => dir.delete(recursive: true));
    final invalid = Uint8List.fromList(utf8.encode('<svg/>'));
    final calls = <String>[];
    final cache = BrandCache(
      {'autoBrand': true},
      () async => dir,
      () async => true,
      catalog: networkEmblems,
      fetch: (mark) async {
        calls.add(mark.id);
        return invalid;
      },
    );
    addTearDown(cache.dispose);
    final mark = networkEmblems.first;
    final old = await _swatch(1);
    cache.slot(mark).value = old;
    await cache.start();
    expect(calls, unorderedEquals(networkEmblems.map((m) => m.id)));
    expect(cache.slot(mark).value, same(old));
    expect(cache.count, 1);
    expect(dir.listSync(), isEmpty);
    await expectLater(
      NetworkArtwork.render(mark, invalid),
      throwsFormatException,
    );
  });

  testWidgets(
    'network selection, live preview and stored pass share cache slots and survive an issuer edit',
    (t) async {
      await boot(t, classic: true);
      final cache = BrandCache(
        {},
        () async => null,
        () async => false,
        fetch: (_) => fail('offline fixture must not fetch images'),
      );
      // Inject into the same Ledger scope used by sheets and full-screen routes.
      // An Overview-only fixture would bypass the actual inherited cache.
      final dynamic app = t.state(find.byType(Ledger));
      app.brands = cache;
      t.widget<Overview>(find.byType(Overview)).restart();
      await t.pumpAndSettle();
      expect(t.widget<Overview>(find.byType(Overview)).brands, same(cache));
      expect(cache.enabled, isFalse);
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        device,
        (call) async => call.method == 'pickEmblem' ? png : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(device, null));
      final images = <CardNetwork, Uint8List>{};
      final context = t.element(find.byType(Overview));
      Future<Uint8List> preload(int n) async {
        final bytes = await t.runAsync(() async {
          final data = await _swatch(n);
          await precacheImage(MemoryImage(data), context);
          return data;
        });
        return bytes!;
      }

      for (final network in _expected.keys) {
        images[network] = await preload(network.index);
      }
      expect(images.values.map(base64Encode).toSet(), hasLength(7));
      final replacement = await preload(8);
      final book = bookOf(t);
      final original = book.usable.first;
      final balance = book.balance(original.id);
      await tap(t, 4);
      final pass = _key('bank-0'), preview = _key('pass-preview');
      await t.tapAt(t.getTopLeft(pass) + const Offset(60, 25));
      await t.pumpAndSettle();
      for (final mark in networkEmblems) {
        final network = mark.network;
        final art = images[network]!;
        await showAndTap(t, '编辑');
        await showAndTap(t, const Key('card-network'));
        final picker = find.byType(BottomSheet);
        expect(picker, findsOneWidget);
        if (mark == networkEmblems.first) {
          for (final e in networkEmblems) {
            expect(_inside(picker, find.text(e.network.label)), findsOneWidget);
            expect(_inside(picker, _mark(e.network)), findsNothing);
            cache.slot(e).value = images[e.network];
          }
          await t.pump();
          for (final e in networkEmblems) {
            _checkImage(t, picker, e.network, images[e.network]!);
            final label = _inside(picker, find.text(e.network.label));
            final icon = _inside(picker, _mark(e.network));
            expect(t.getCenter(icon).dy, closeTo(t.getCenter(label).dy, 1));
          }
          expect(_inside(picker, _mark(CardNetwork.none)), findsNothing);
        }
        await t.tap(_inside(picker, _mark(network)));
        await t.pumpAndSettle();
        _checkImage(t, preview, network, art);
        if (mark == networkEmblems.first) {
          cache.slot(mark).value = null;
          await t.pump();
          expect(_inside(preview, find.text(network.label)), findsOneWidget);
          expect(_inside(preview, _mark(network)), findsNothing);
          cache.slot(mark).value = art;
          await t.pump();
          _checkImage(t, preview, network, art);
        }
        await tap(t, const Key('card-save'));
        expect(book.card(original.id)!.network, network);
        _checkImage(t, pass, network, art);
        cache.slot(mark).value = null;
        await t.pump();
        expect(_inside(pass, find.text(network.label)), findsOneWidget);
        expect(_inside(pass, _mark(network)), findsNothing);
        cache.slot(mark).value = replacement;
        await t.pump();
        _checkImage(t, pass, network, replacement);
        cache.slot(mark).value = art;
        await t.pump();
        _checkImage(t, pass, network, art);
      }
      final selected = networkEmblems.last.network;
      await showAndTap(t, '编辑');
      await showAndTap(t, '选择图标');
      await showAndTap(t, const Key('mark-photo'));
      _checkImage(t, preview, selected, images[selected]!);
      await tap(t, const Key('card-save'));
      _checkImage(t, pass, selected, images[selected]!);
      final saved = decodeBook(encodeBook(book)).card(original.id)!;
      expect(saved.network, selected);
      expect(saved.emblem, png);
      expect(book.balance(saved.id), balance);
      expect(t.takeException(), isNull);
    },
  );
}
