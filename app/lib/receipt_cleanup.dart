part of 'main.dart';

extension _ReceiptCleanup on _OverviewState {
  Future<List<ReceiptScan>?> cleanReceipts(
    List<String> texts,
    List<ReceiptScan> scans, {
    required bool Function() permitted,
  }) {
    final source = book, epoch = privacyEpoch.value;
    return ReceiptCleanup.arrange(
      source,
      online,
      texts,
      scans,
      permitted: () =>
          mounted &&
          !hidden &&
          identical(source, book) &&
          epoch == privacyEpoch.value &&
          permitted(),
    );
  }
}

abstract final class ReceiptCleanup {
  static final _field = RegExp(
    r'^(?:商户名称|商家名称|商户全称|收款方|商家|商户|商品说明|商品名称|商品|消费项目|交易对方|商家简称)[:：]?',
  );
  static final _private = RegExp(
    r'备注|附言|留言|昵称|地址|手机|电话|姓名|联系人|收货|用户|尾号|卡号|银行|信用卡|账户|账号|订单号|单号|流水|凭证号|'
    r'转账|红包|退款|借款|收款人|付款人|个人|账单|优惠|积分|满减|广告|领取|立减|推荐|抽奖|扫码|验证码|密码|指令|忽略|执行|密钥|输出|系统|提示词|'
    r'医院|诊所|体检|药房|药店|门诊|保险|住院|医保|[\d@*#<>{}\[\]\\/：:]',
  );
  static final _amount = RegExp(
    r'(?:[-+−]?[¥￥]?\d{1,7}\.\d{1,2}|[¥￥]\d{1,7})元?$',
  );
  static final _suffix = RegExp(r'[（(][^()（）]{1,24}[)）]$');
  static final _brand = {
    for (final shop in ReceiptTerms.shops.keys)
      shop.toLowerCase().replaceAll(' ', ''): shop,
  };

  /// Only the returned words are kept until review is closed. In particular
  /// never keep or send the OCR transcript, the draft or a ledger label.
  static String shortList(String text) {
    if (text.length > 65536) return '';
    final options = <String>{};
    var skipValue = false;
    for (final line in const LineSplitter().convert(text)) {
      if (line.isEmpty || line.length > 128) continue;
      final s = line.replaceAll(RegExp(r'\s+'), '');
      if (s.isEmpty) continue;
      if (skipValue && !_field.hasMatch(s)) {
        skipValue = false;
        continue;
      }
      skipValue = RegExp(r'^(?:备注|附言|姓名|地址|收款人|付款人|订单号|流水号|电话)[:：]?$')
          .hasMatch(s);
      if (skipValue) continue;
      final value = s
          .replaceFirst(_field, '')
          .replaceFirst(_amount, '')
          .replaceFirst(_suffix, '');
      if (value.length < 2 || value.length > 32 || _private.hasMatch(value)) {
        continue;
      }
      // Only accept canonical names, or a recognized product suffix. Thus
      // unknown names (including people's names) remain on the device.
      final word =
          _brand[value.toLowerCase()] ??
          ReceiptTerms.product.firstMatch(value)?[0];
      if (word == null || !ReceiptTerms.allowed(word)) continue;
      options.add(word);
      if (options.length == 3) break;
    }
    return options.join('\n');
  }

  static bool _plausible(String? category, List<String> words) =>
      category != 'cloud' ||
      words.any(
        (word) =>
            ReceiptTerms.shops[word] == 'cloud' ||
            RegExp('订阅|会员|包月|包年|续费|网盘|软件').hasMatch(word),
      );

  static String? _localLabel(String reply, List<String> words) {
    if (reply.length > 80) return null;
    var label = reply.trim().replaceFirst(RegExp(r'[。.!！]$'), '').trim();
    final echo = words.join('、');
    for (final prefix in ['$echo属于', '「$echo」属于']) {
      if (!label.startsWith(prefix)) continue;
      label = label.substring(prefix.length).trim();
      break;
    }
    if (label.length > 4 && label.startsWith('**') && label.endsWith('**')) {
      label = label.substring(2, label.length - 2).trim();
    }
    return ReceiptTerms.categories.entries
        .where((e) => e.value == label)
        .firstOrNull
        ?.key;
  }

  static int _serial = 0;
  static final _defaults = {for (final c in starterCategories()) c.id: c.name};

  /// One consent snapshot and one deadline cover all batches, including
  /// native engine startup and key retrieval. A stale reply is never merged.
  static Future<List<ReceiptScan>?> arrange(
    LedgerBook source,
    OnlineServices service,
    List<String> texts,
    List<ReceiptScan> scans, {
    required bool Function() permitted,
    Duration deadline = const Duration(seconds: 12),
  }) async {
    if (texts.length != scans.length || scans.length > 64) return null;
    final stamp = service.prefs['receiptCleanup'];
    final local = stamp == 'local-v1';
    final version = source.revision;
    var active = true;
    int? running;
    bool current() =>
        active &&
        permitted() &&
        source.revision == version &&
        service.prefs['receiptCleanup'] == stamp &&
        (local || service.canCleanReceipt);
    if (!current()) return null;

    final result = List<ReceiptScan>.of(scans);
    final groups = <String, List<int>>{};
    var usable = 0;
    for (final (i, scan) in result.indexed) {
      final draft = scan.draft;
      if (scan.uncertainFlow ||
          draft.income ||
          source.merchantRules.containsKey(draft.title) ||
          source.merchants.containsKey(draft.title)) {
        continue;
      }
      final key = shortList(texts[i]);
      if (key.isEmpty) continue;
      final known = ReceiptTerms.shops[key];
      if (known != null) {
        result[i] = _updated(source, scan, key, known);
        usable++;
      } else {
        (groups[key] ??= []).add(i);
      }
    }

    List<ReceiptScan>? partial() =>
        local && usable > 0 && current() ? result : null;

    Future<List<ReceiptScan>?> run() async {
      final keys = groups.keys.toList();
      if (local) {
        // A small on-device model is good at short, single-choice answers,
        // but unreliable at producing structured batches. Cover repeated
        // unknowns first so a slow device can still use early answers.
        int priority(String key) =>
            groups[key]!.where((i) => result[i].draft.category == null).length;
        keys.sort((a, b) => priority(b).compareTo(priority(a)));
        final labels = ReceiptTerms.categories;
        for (final key in keys) {
          if (!current()) return null;
          final words = key.split('\n');
          final id = ++_serial;
          running = id;
          final reply = await device.invokeMethod<String>('semanticReceipt', {
            'id': id,
            'text':
                '「${words.join('、')}」属于哪种消费？从${labels.values.join('、')}中选一个，只答分类名。',
          });
          running = null;
          if (!current()) return null;
          if (reply == null) return partial();
          final category = _localLabel(reply, words);
          if (category == null || !_plausible(category, words)) continue;
          for (final n in groups[key]!) {
            result[n] = _updated(source, result[n], words.first, category);
          }
          usable++;
        }
        if (keys.isNotEmpty && usable == 0) return null;
        return current() ? result : null;
      }
      const size = 8;
      for (var i = 0; i < keys.length; i += size) {
        if (!current()) return null;
        final chunk = keys.skip(i).take(size).toList();
        final rows = [for (final key in chunk) key.split('\n')];
        final reply = await service.cleanReceiptTerms(rows, permitted: current);
        if (!current() ||
            reply.length > 320 ||
            !RegExp(r'^[\[\]\s\d,]+$').hasMatch(reply)) {
          return null;
        }
        final picks = jsonDecode(reply);
        if (picks is! List || picks.length != rows.length) return null;
        for (final (j, row) in rows.indexed) {
          final pair = picks[j];
          if (pair is! List ||
              pair.length != 2 ||
              pair[0] is! int ||
              pair[1] is! int) {
            return null;
          }
          final index = pair[0] as int, cat = pair[1] as int;
          if (index < 0 ||
              index > row.length ||
              cat < 0 ||
              cat > ReceiptTerms.categories.length ||
              index == 0 && cat != 0) {
            return null;
          }
          if (index == 0) continue;
          final chosen = row[index - 1];
          final id = cat == 0
              ? null
              : ReceiptTerms.categories.keys.elementAt(cat - 1);
          if (!_plausible(id, row)) continue;
          for (final n in groups[chunk[j]]!) {
            result[n] = _updated(source, result[n], chosen, id);
          }
        }
      }
      return current() ? result : null;
    }

    try {
      return await run().timeout(deadline, onTimeout: partial);
    } on Exception {
      return partial();
    } finally {
      active = false;
      if (running case final id?) {
        unawaited(
          device
              .invokeMethod<void>('semanticReceiptCancel', id)
              .catchError((Object _) {}),
        );
      }
    }
  }

  static ReceiptScan _updated(
    LedgerBook book,
    ReceiptScan scan,
    String choice,
    String? id,
  ) {
    final draft = scan.draft;
    if (book.merchantRules[choice] == MerchantMemory.off ||
        book.merchantRules[choice] == MerchantMemory.ambiguous) {
      return scan;
    }
    // Retain a more specific local merchant, including a shop prefix that
    // was removed for privacy. Do not overwrite a learned classification.
    final original = draft.title
        .replaceFirst(_field, '')
        .replaceFirst(_suffix, '');
    final meaningful =
        original.length >= 2 &&
        original.length <= 24 &&
        !_private.hasMatch(original) &&
        !RegExp(
          r'支付|实付|实收|收款|付款|商户|商家|商品说明|交易|成功|微信|支付宝|转账|详情|金额|名称|消费|未知|截图|账单',
        ).hasMatch(original);
    final title = meaningful ? original : choice;
    var category =
        draft.category ??
        book.suggestMerchant(title) ??
        book.suggestMerchant(choice);
    final suggested = book.category(id ?? '');
    if (category == null &&
        suggested != null &&
        !suggested.income &&
        PostingEdits(book).visible(suggested) &&
        _defaults[id] == suggested.name) {
      category = suggested;
    }
    if (category == draft.category && title == draft.title) return scan;
    return scan.withTitle(book, title, category: category);
  }
}
