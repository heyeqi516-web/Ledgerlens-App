part of 'services.dart';

class Brand {
  const Brand(this.name, this.aliases, this.id, [this.pkg = '', this.art = '']);
  final String name, aliases, id, pkg, art;
  List<(String, String)> get reviewed => _cleanMarks[id] ?? const [];
  String? get perfectPackage =>
      _perfectPackages.contains(pkg) ? pkg : _perfectById[id];
  bool get market => pkg.isNotEmpty;
}

// Network emblems are separate from banking apps (e.g. UnionPay and 云闪付).
// Only identifiers and reviewed URLs ship. Downloads follow the brand policy.
class NetworkEmblem extends Brand {
  const NetworkEmblem(
    this.network,
    String name,
    this.file,
    this.digest,
    this.vectorDigest,
  ) : super('$name · 卡组织', '', 'network-$file');
  final CardNetwork network;
  final String file, digest, vectorDigest;

  String get vectorFile => network == CardNetwork.amex ? 'amex' : file;
  Iterable<Uri> get vectorSources {
    final (repo, revision, folder) = network == CardNetwork.amex
        ? (
            'gilbarbara/logos',
            '875d71c5a8e4aa90a33f8b3ea15b8945de9cc183',
            'logos',
          )
        : (
            'aaronfagan/svg-credit-card-payment-icons',
            '6dd023ae32415ed7b01bf809f15a25613a52098c',
            'logo',
          );
    final path = '$folder/$vectorFile.svg';
    return [
      Uri.https('cdn.jsdelivr.net', '/gh/$repo@$revision/$path'),
      Uri.https('raw.githubusercontent.com', '/$repo/$revision/$path'),
    ];
  }

  bool acceptsVector(Uint8List bytes) =>
      bytes.length <= 65536 && sha256.convert(bytes).toString() == vectorDigest;

  // Keep a verified PNG fallback for offline upgrades and mirrors missing SVGs.
  @override
  List<(String, String)> get reviewed => [
    (
      'https://raw.githubusercontent.com/That-Ambuj/payment-logos-png/c18f6f69808fc1dd22c5c9214ddf14412abd1654/assets/cards/$file.png',
      digest,
    ),
    (
      'https://cdn.jsdelivr.net/gh/That-Ambuj/payment-logos-png@c18f6f69808fc1dd22c5c9214ddf14412abd1654/assets/cards/$file.png',
      digest,
    ),
  ];
}

const networkEmblems = <NetworkEmblem>[
  NetworkEmblem(
    CardNetwork.unionPay,
    '银联',
    'unionpay',
    'd64939ebc564ea79964fe860b3bce73c2d2d570de594057dc231c144f964398b',
    '9352f48b6796a44cf70abf5c06dfe5636c492804ff61e40decb547e5ad36c164',
  ),
  NetworkEmblem(
    CardNetwork.visa,
    'Visa',
    'visa',
    '913c07987e49c0510c634d23c42f99abbafcba2dd099c8ed26c3f59c799936c5',
    '8d837bb887be5ac1a959c8bfc8874dc35d1571d5953efa560b1f317ed6f56bb4',
  ),
  NetworkEmblem(
    CardNetwork.mastercard,
    'Mastercard',
    'mastercard',
    '2cf1308bafe4fb51b9bc1a4b2c007e6cbf59bfe2b255fded7cc9d22456429ba0',
    '1c8f56fb410ec06e8467423cec0fb9fe54d6b18eba703591548d3159e744496b',
  ),
  NetworkEmblem(
    CardNetwork.amex,
    'American Express',
    'american-express',
    'c528c0f9afe2a0d3caa58dfb3bac6cc646802a4b685f3606d1b68f6af098de30',
    '7fd80abac8d1a35f065597d82a1f07f73624281de91f74c1fdce7bb244ea013e',
  ),
  NetworkEmblem(
    CardNetwork.jcb,
    'JCB',
    'jcb',
    'a1c4cc2d79af48f0d935a27bedb5259b1a2743a371643fe0b5f7aa5b2d85d36e',
    '5feacae1824b67253308bf7e85e5d128bacf834d6c422370eb4ecafd206444dc',
  ),
  NetworkEmblem(
    CardNetwork.discover,
    'Discover',
    'discover',
    'b8aa2fba759b8c33905201afa7e8304ef00d48d5cf183a6e2a5b387dfee949d8',
    '8ef8d5002bc7364c2468f24156a6cb5bd9321a4461f4fda5de5aa21cfc9a13ca',
  ),
  NetworkEmblem(
    CardNetwork.diners,
    'Diners Club',
    'diners',
    'c75ef583ef6eb31da87a95658edcfe68d745d1cecb5312830d7053bb97f87a16',
    '3fff05e537bf45e3d8b2e76e861654b5cb9e519eb98fef267d76b1a2060008b8',
  ),
];

String _brandKey(String s) =>
    _compactMark(s)
        .replaceAll('é', 'e')
        .replaceAll(RegExp(r'[+·：:（）()！!]'), '');

final _namedBrands = {for (final b in commonBrands) b.name: b};
final featuredBrands = {for (final n in _featuredNames) _namedBrands[n]!};
final _brandAliases = <String, Brand>{
  for (final e in _additionalAliases.entries)
    _brandKey(e.key): _namedBrands[e.value]!,
  for (final b in commonBrands)
    for (final n in [b.name, ...b.aliases.split(' ')])
      if (n.isNotEmpty) _brandKey(n): b,
};
final _suffixes = RegExp(
  r'(家庭版|家庭组|家庭|个人版|[0-9]+(?:gb|tb)|话费套餐|话费|宽带|信用卡|储蓄卡|借记卡|银行卡|钱包|支付|会员|订阅|年付|月付|年费|月费|月卡|季卡|年卡|超级会员|大会员|余额|零钱|自动续费|充值|通行证|标准版?|高级版?|连续包月|plus|pro|premium|vip|卡|[0-9]{4})[+ ]*$',
);
Brand? matchBrand(String name) {
  var q = _brandKey(name);
  for (var n = 0; n < 4 && q.isNotEmpty; n++) {
    final b = _brandAliases[q];
    if (b != null) return b;
    final shorter = q.replaceFirst(_suffixes, '');
    if (shorter == q) break;
    q = shorter;
  }
  return null;
}

List<Brand> findBrands(String input) {
  final query = _brandKey(input);
  if (query.isEmpty) return input.trim().isEmpty ? commonBrands : const [];
  final exact = matchBrand(input);
  final prefix = <Brand>{}, rest = <Brand>{};
  for (final e in _brandAliases.entries) {
    if (e.key.startsWith(query)) {
      prefix.add(e.value);
    } else if (e.key.contains(query)) {
      rest.add(e.value);
    }
  }
  return <Brand>{?exact, ...prefix, ...rest}.toList();
}

const commonBrands = <Brand>[
  ...starterBrands,
  ..._moreBrands,
  ..._extraBrands,
  ...networkEmblems,
];
const starterBrands = <Brand>[
  Brand(
    '支付宝',
    '花呗 余额宝 支付宝花呗 alipay zfb',
    '5294_1798535862',
    'com.eg.android.AlipayGphone',
  ),
  Brand(
    '微信',
    '微信支付 微信钱包 微信零钱 微信零钱通 零钱通 wechat weixin wx',
    '10910_1797391419',
    'com.tencent.mm',
  ),
  Brand('招商银行', '招行 cmb', '6504_1798550031', 'cmb.pb'),
  Brand('中国工商银行', '工商银行 工行 icbc', '2795_1798075392', 'com.icbc'),
  Brand('中国建设银行', '建设银行 建行 ccb', '10647_1797558939', 'com.chinamworld.main'),
  Brand('中国农业银行', '农业银行 农行 abc', '253026_1792991076', 'com.android.bankabc'),
  Brand('中国银行', '中行 boc', '263439_1797652389', 'com.chinamworld.bocmbci'),
  Brand('交通银行', '交行 bocom bcm', '42290899_1798182262', 'com.bankcomm.Bankcomm'),
  Brand('云闪付', '银联 unionpay', '10927_1798013532', 'com.unionpay'),
  Brand('京东', 'jd 京东商城 jingdong', '7193_1798517112', 'com.jingdong.app.mall'),
  Brand('淘宝', 'taobao', '5080_1798251569', 'com.taobao.taobao'),
  Brand('拼多多', 'pdd', '12181027_1798527539', 'com.xunmeng.pinduoduo'),
  Brand('美团', '美团月付 meituan', '11109_1797474882', 'com.sankuai.meituan'),
  Brand('瑞幸咖啡', '瑞幸 luckin', '52562383_1798508919', 'com.lucky.luckyclient'),
  Brand('星巴克', 'starbucks', '10943958_1797926949', 'com.starbucks.cn'),
  Brand('麦当劳', 'mcdonalds', '12264193_1797386442', 'com.mcdonalds.gma.cn'),
  Brand('肯德基', 'kfc', '10045746_1797218428', 'com.yek.android.kfc.activitys'),
  Brand('抖音', 'douyin', '42350811_1797934279', 'com.ss.android.ugc.aweme'),
  Brand(
    '哔哩哔哩',
    'B站 bilibili 哔站 大会员季卡 哔哩哔哩大会员',
    '73622_1798087192',
    'tv.danmaku.bili',
  ),
  Brand('爱奇艺', 'iqiyi', '7720_1798094339', 'com.qiyi.video'),
  Brand('腾讯视频', '', '3040_1798554881', 'com.tencent.qqlive'),
  Brand(
    '网易云音乐',
    '网易云 黑胶VIP 黑胶VIP年付',
    '1168851_1798452259',
    'com.netease.cloudmusic',
  ),
  Brand('QQ音乐', 'qqmusic', '6259_1797389372', 'com.tencent.qqmusic'),
  Brand('QQ', 'QQ钱包', '6633_1798506322', 'com.tencent.mobileqq'),
  Brand('铁路12306', '12306', '10331030_1798279419', 'com.MobileTicket'),
  Brand(
    '滴滴出行',
    '滴滴 didi 滴滴打车 滴滴快车 滴滴单车 青桔单车',
    '288717_1798171249',
    'com.sdu.didi.psnger',
  ),
  Brand('京东金融', '京东白条 白条', '10914638_1798000602', 'com.jd.jrapp'),
  Brand(
    '中国邮政储蓄银行',
    '邮储银行 邮储 psbc 邮政储蓄银行',
    '42396811_1798426829',
    'com.yitong.mbank.psbc',
  ),
  Brand(
    '平安口袋银行',
    '平安银行 平安 pab',
    '42268171_1796370204',
    'com.pingan.paces.ccms',
  ),
  Brand('中信银行', '中信 citic', '146845_1797429632', 'com.ecitic.bank.mobile'),
  Brand(
    '中国移动',
    '10086 中国移动话费 移动话费 中国移动话费套餐 移动话费套餐 移动宽带 中国移动宽带',
    '1105826_1798449079',
    'com.greenpoint.android.mc10086.activity',
  ),
  Brand(
    '中国联通',
    '10010 中国联通宽带 中国联通话费 联通 联通话费 联通宽带 中国联通话费套餐 联通话费套餐',
    '3722_1797345428',
    'com.sinovatech.unicom.ui',
  ),
  Brand(
    '中国电信',
    '10000 中国电信宽带 电信宽带 中国电信话费 电信 电信话费 中国电信话费套餐 电信话费套餐',
    '86073_1797320689',
    'com.ct.client',
  ),
  Brand('王者荣耀', '王者 wzry', '12127266_1798506219', 'com.tencent.tmgp.sgame'),
  Brand('和平精英', '', '52575843_1794464538', 'com.tencent.tmgp.pubgmhd'),
  Brand('豆包', '', '54330344_1798542891', 'com.larus.nova'),
  Brand('Netflix', '奈飞 网飞', 'netflix'),
  Brand('ChatGPT', 'OpenAI', 'chatgpt'),
  Brand('GitHub', '', 'github'),
  Brand('Copilot', 'GitHubCopilot', 'github-copilot'),
  Brand('Claude', 'ClaudeMax5x ClaudeMax20x', 'claude-ai'),
  Brand('DeepSeek', '深度求索', 'deepseek'),
  Brand('Spotify', '', 'spotify'),
  Brand('Steam', '', 'steam'),
  Brand('Apple', '苹果 ApplePay', 'apple'),
  Brand('Apple Music', '', 'apple-music'),
  Brand('Google', '谷歌', 'google'),
  Brand('YouTube', '油管', 'youtube'),
  Brand('Discord', '', 'discord'),
  Brand(
    'Gemini',
    'GoogleAIPro GoogleAIUltra GoogleGemini GoogleOneAIPro GoogleOneAIPremium',
    'google-gemini',
  ),
  Brand('PayPal', '贝宝', 'paypal'),
  Brand('Dropbox', '', 'dropbox'),
  Brand('Epic Games', 'epic', 'epic-games'),
  Brand('Figma', '', 'figma'),
  Brand('Adobe', '', 'adobe'),
];

bool brandSizeOk(int w, int h) =>
    w >= 64 && h >= 64 && w <= h * 2.3 && h <= w * 2;

final _reviewedDigests = {
  for (final choices in _cleanMarks.values)
    for (final entry in choices) entry.$2,
};

// Some official icons exist only at 32 or 48 px. Make the size exception
// specific to verified artwork, never to arbitrary search results.
bool reviewedSmallMark(Uint8List data) =>
    _reviewedDigests.contains(sha256.convert(data).toString());

extension BrandDownload on MarkSearch {
  Future<Uint8List?> networkVector(NetworkEmblem mark) async {
    if (!networkEmblems.contains(mark)) throw const FormatException();
    for (final uri in mark.vectorSources) {
      _check();
      try {
        final bytes = await _get(uri, 65536);
        _check();
        if (mark.acceptsVector(bytes)) return bytes;
      } on ServiceCancelled {
        rethrow;
      } catch (_) {
        _check();
      }
    }
    return null;
  }

  Future<Uint8List> brandBytes(Brand brand, {bool refresh = false}) async =>
      (await loadBrand(brand, refresh: refresh)).data;

  Future<({Uint8List data, bool perfect})> loadBrand(
    Brand brand, {
    bool refresh = false,
    bool allowFallback = true,
  }) async {
    if (!commonBrands.contains(brand)) throw const FormatException();
    _check();
    final pkg = brand.perfectPackage;
    if (pkg != null && const bool.fromEnvironment('dart.library.ui')) {
      try {
        final layers = await Future.wait([_layer(pkg, 0), _layer(pkg, 1)]);
        _check();
        final bytes = await composePerfect(layers.first, layers.last);
        _check();
        return (data: bytes, perfect: true);
      } on ServiceCancelled {
        rethrow;
      } catch (_) {
        _check();
        if (!allowFallback) rethrow;
      }
    }
    final data = await _ordinaryBrand(brand, refresh: refresh);
    _check();
    return (data: data, perfect: false);
  }

  Future<Uint8List> _layer(String pkg, int i) async {
    const repo = 'pzcn/Perfect-Icons-Completion-Project';
    final path = 'icons/$pkg/$i.png';
    // Both URLs refer to the same immutable revision, never to a branch.
    for (final url in [
      Uri.https('cdn.jsdelivr.net', '/gh/$repo@$perfectRevision/$path'),
      Uri.https('raw.githubusercontent.com', '/$repo/$perfectRevision/$path'),
    ]) {
      _check();
      try {
        final bytes = await _get(url, 768 * 1024);
        if (bytes.length > 24 &&
            ByteData.sublistView(bytes).getUint32(0) == 0x89504e47) {
          return bytes;
        }
      } on ServiceCancelled {
        rethrow;
      } catch (_) {
        _check();
      }
    }
    throw const FormatException('图层暂不可用');
  }

  Future<Uint8List> _ordinaryBrand(Brand brand, {required bool refresh}) async {
    if (brand.reviewed.isNotEmpty) {
      // A CDN can replace the bytes at the same URL during a sale.
      // Only a reviewed copy can replace a previously cached image.
      for (final (url, expected) in brand.reviewed) {
        _check();
        try {
          final bytes = await _get(Uri.parse(url), 768 * 1024);
          if (supportedMark(bytes) &&
              sha256.convert(bytes).toString() == expected) {
            return bytes;
          }
        } on ServiceCancelled {
          rethrow;
        } catch (_) {
          // Try the next approved source.
        }
      }
      throw const FormatException('精选图标暂不可用');
    }
    final remote = _artworkUrls[brand.id];
    if (remote != null) {
      if (brand.name == '米哈游') {
        try {
          return await _get(Uri.parse(remote), 768 * 1024);
        } on ServiceCancelled {
          rethrow;
        } catch (_) {
          return brandBytes(matchBrand('米游社')!);
        }
      }
      return _get(Uri.parse(remote), 768 * 1024);
    }
    if (brand.id == 'manner-coffee') {
      return _get(
        Uri.https(
          'www.wearemanner.com',
          '/themes/sh.manner/public/assets/images/manner-logo.png',
        ),
        768 * 1024,
      );
    }
    if (brand.art.isNotEmpty) {
      final uri = Uri.https(
        'is1-ssl.mzstatic.com',
        '/image/thumb/${brand.art}/180x180bb.png',
      );
      final bytes = await _get(uri, 768 * 1024);
      if (supportedMark(bytes)) return bytes;
      throw const FormatException('无可用图标');
    }
    var id = brand.id;
    if (brand.market && refresh) {
      try {
        final page = utf8.decode(
          await _get(
            Uri.https('sj.qq.com', '/appdetail/${brand.pkg}'),
            1200000,
          ),
          allowMalformed: true,
        );
        final prefix = id.split('_').first;
        final latest = RegExp(
          'https://pp.myapp.com/ma_icon/0/icon_(${prefix}_[0-9]{10})/256',
        ).firstMatch(page)?[1];
        if (latest != null && latest.compareTo(id) >= 0) id = latest;
      } catch (_) {
        /* Keep last verified version. */
      }
    }
    final urls = brand.market
        ? [
            for (final size in [256, 128])
              Uri.https('pp.myapp.com', '/ma_icon/0/icon_$id/$size'),
          ]
        : id == 'netflix' || _selfFirst.contains(id)
        ? [MarkSource.self.image(id), MarkSource.dashboard.image(id)]
        : [MarkSource.dashboard.image(id), MarkSource.self.image(id)];
    for (final url in urls) {
      _check();
      try {
        final bytes = await _get(url, 768 * 1024);
        if (!supportedMark(bytes)) continue;
        // Some public directories return a banner under the same ID.
        // Try the other directory before handing it to the image decoder.
        if (bytes.length >= 24 && bytes[0] == 0x89) {
          final header = ByteData.sublistView(bytes);
          if (!brandSizeOk(header.getUint32(16), header.getUint32(20))) {
            continue;
          }
        }
        return bytes;
      } catch (_) {
        continue;
      }
    }
    throw const FormatException('无可用图标');
  }
}
