part of 'book.dart';

const currencies = {
  'CNY': '人民币',
  'USD': '美元',
  'HKD': '港币',
  'EUR': '欧元',
  'GBP': '英镑',
  'JPY': '日元',
  'AUD': '澳元',
  'CAD': '加元',
  'SGD': '新加坡元',
  'KRW': '韩元',
  'TWD': '新台币',
  'CHF': '瑞士法郎',
  'THB': '泰铢',
  'MYR': '马来西亚林吉特',
  'NZD': '新西兰元',
  'INR': '印度卢比',
  'MOP': '澳门元',
  'TRY': '土耳其里拉',
  'PHP': '菲律宾比索',
  'IDR': '印尼卢比',
  'VND': '越南盾',
  'RUB': '俄罗斯卢布',
  'AED': '阿联酋迪拉姆',
  'SEK': '瑞典克朗',
  'DKK': '丹麦克朗',
  'PLN': '波兰兹罗提',
  'NOK': '挪威克朗',
  'BRL': '巴西雷亚尔',
  'USDC': 'USD Coin',
  'BNB': '币安币',
  'BTC': '比特币',
  'ETH': '以太币',
  'USDT': '泰达币',
  'SOL': 'Solana',
  'DOGE': '狗狗币',
};
const coinIds = {
  'BTC': 'bitcoin',
  'ETH': 'ethereum',
  'USDT': 'tether',
  'SOL': 'solana',
  'DOGE': 'dogecoin',
  'USDC': 'usd-coin',
  'BNB': 'binancecoin',
};

enum AccountType {
  bank('储蓄卡'),
  credit('信用卡'),
  payLater('信用支付'),
  debit('借记卡'),
  virtual('虚拟卡'),
  store('商店余额'),
  pocket('钱包'),
  cash('现金'),
  transit('交通卡'),
  debt('借入'),
  loan('借出'),
  advance('垫付'),
  installment('分期'),
  other('其他');

  const AccountType(this.label);
  final String label;
  bool get isBankCard =>
      this == bank || this == debit || this == credit || this == virtual;
  bool get debtLike =>
      this == credit || this == debt || this == payLater || this == installment;
  bool get receivableOrDebt => claim || this == debt || this == installment;
  bool get claim => this == loan || this == advance;
}

enum CardNetwork {
  none('无'),
  unionPay('银联'),
  visa('Visa'),
  mastercard('Mastercard'),
  amex('American Express'),
  jcb('JCB'),
  discover('Discover'),
  diners('Diners Club');

  const CardNetwork(this.label);
  final String label;
}

class Account {
  Account(
    this.id,
    this.name,
    this._opening, {
    this.exactOpening,
    this.type = AccountType.pocket,
    this._unit = 'CNY',
    this.tail = '',
    this.style = 0,
    this.icon = 0,
    this.emblem = '',
    this.cardImage = '',
    this.network = CardNetwork.none,
    this.bank,
    this.track = true,
    this.included = true,
    this.archived = false,
    this.note = '',
    this.limit = 0,
    this.dueDay = 0,
    this.origin = '',
    this.principal = 0,
  });
  final String id;
  String name, _unit, tail, note, emblem, cardImage;
  CardNetwork network;
  // Old backups had only an icon and account label. Preserve that state
  // separately from explicitly clearing the issuing bank.
  String? bank;
  int _opening, style, icon, limit, dueDay, principal;
  ExactMinor? exactOpening;
  int get opening => _opening;
  set opening(int amount) {
    if (_opening != amount) exactOpening = null;
    _opening = amount;
  }

  String get unit => _unit;
  set unit(String code) {
    if (_unit != code) exactOpening = null;
    _unit = code;
  }

  String origin;
  bool track, included, archived;
  AccountType type;
  bool get showTail => tail.isNotEmpty && !name.endsWith(' · $tail');
  String get subtitle => !showTail ? type.label : '${type.label}  ·  $tail';
}

class Quote {
  const Quote(
    this.micros,
    this.date,
    this.from, {
    this.manual = false,
    this.exactMicros,
  });
  final ExactMinor? exactMicros;
  final int micros;
  final String date, from;
  final bool manual;
}

int _roundedRatio(BigInt top, BigInt bottom) {
  if (bottom <= BigInt.zero) throw const FormatException('报价无效');
  final result = (top.abs() + bottom ~/ BigInt.two) ~/ bottom;
  if (!result.isValidInt) throw const FormatException('金额超出范围');
  return result.toInt() * top.sign;
}

extension Balances on LedgerBook {
  // Names must stay unique in exports and text-based pickers. A bank,
  // however, can issue multiple cards. Never rename an existing sibling.
  String? accountLabel(
    String input,
    AccountType type,
    String tail, {
    Account? editing,
  }) {
    var base = input.trim();
    if (base.isEmpty || base.length > 48) return null;
    final used = {
      for (final a in accounts)
        if (a.id != editing?.id) a.name.trim(),
    };
    if (!type.isBankCard) return used.contains(base) ? null : base;
    // Refresh the generated last-four label if the card was reissued.
    if (editing != null &&
        editing.name == base &&
        editing.tail != tail &&
        RegExp(r'^\d{4}$').hasMatch(editing.tail) &&
        !editing.showTail &&
        base.length > 7) {
      final stem = base.substring(0, base.length - 7).trimRight();
      // Never shorten a unique nickname from an older backup on reissue.
      if (used.contains(stem)) base = stem;
    }
    if (!used.contains(base)) return base;
    String withSuffix(String token) {
      final suffix = ' · $token';
      var end = math.min(base.length, 48 - suffix.length);
      // A user-supplied name can contain supplementary Unicode characters.
      if (end < base.length &&
          end > 0 &&
          (base.codeUnitAt(end - 1) & 0xfc00) == 0xd800) {
        end--;
      }
      return base.substring(0, end).trimRight() + suffix;
    }

    if (RegExp(r'^\d{4}$').hasMatch(tail) && !base.endsWith(' · $tail')) {
      final n = withSuffix(tail);
      if (!used.contains(n)) return n;
    }
    for (int i = 2; ; i++) {
      final n = withSuffix('$i');
      if (!used.contains(n)) return n;
    }
  }

  void setTitleMark(String title, String image) {
    if (title.trim().isEmpty || title.length > 140) {
      throw const FormatException('名称过长或为空');
    }
    if (image.isEmpty) {
      titleMarks.remove(title);
      return;
    }
    if (!titleMarks.containsKey(title) && titleMarks.length >= 512) {
      throw const FormatException('已达商户图标数量上限');
    }
    var total = image.length;
    for (final item in titleMarks.entries) {
      if (item.key != title) total += item.value.length;
    }
    if (total > 2 * 1024 * 1024) throw const FormatException('商户图标合计不能超过 2 MB');
    _checkPng(image);
    titleMarks[title] = image;
  }

  void validateCategoryArt(String value, {Category? replacing}) {
    if (value.isEmpty) return;
    final total = categories
        .where((c) => c != replacing)
        .fold<int>(value.length, (n, c) => n + c.emblem.length);
    if (total > 2 * 1024 * 1024) throw const FormatException('分类图标合计不能超过 2 MB');
    _checkPng(value);
  }

  // Card photos have their own budget. A full-card image is never a
  // candidate for the shared merchant/issuer icon cache.
  void validateCardImage(String value, {Account? replacing}) {
    if (value.isEmpty) return;
    var total = value.length;
    for (final a in accounts) {
      if (a != replacing) total += a.cardImage.length;
    }
    if (total > 6 * 1024 * 1024) throw const FormatException('卡面图片合计不能超过 6 MB');
    const error = FormatException('无效的卡面图片');
    if (value.length > 512000 || value.length % 4 != 0) throw error;
    final bytes = base64Decode(value);
    if (bytes.length < 24 || base64Encode(bytes) != value) throw error;
    final data = ByteData.sublistView(bytes);
    if (data.getUint16(0) != 0xffd8 ||
        data.getUint16(bytes.length - 2) != 0xffd9) {
      throw error;
    }
    // Accept only the bounded, single-frame JPEG emitted by the picker.
    var frame = false;
    for (var i = 2; i + 4 <= bytes.length;) {
      if (bytes[i] != 0xff) throw error;
      final marker = bytes[i + 1];
      final n = data.getUint16(i + 2);
      if (n < 2 || i + 2 + n >= bytes.length - 2) throw error;
      if (marker == 0xda) {
        if (!frame || n < 6) throw error;
        return;
      }
      if (marker == 0xc0) {
        if (frame ||
            n < 11 ||
            bytes[i + 4] != 8 ||
            data.getUint16(i + 5) != 681 ||
            data.getUint16(i + 7) != 1080) {
          throw error;
        }
        frame = true;
      } else if (!const {0xe0, 0xe2, 0xdb, 0xc4, 0xdd}.contains(marker)) {
        throw error;
      }
      i += n + 2;
    }
    throw error;
  }

  void validateEmblem(String value, {Account? replacing}) {
    var total = value.length;
    for (final a in accounts) {
      if (a != replacing) total += a.emblem.length;
    }
    if (total > 4 * 1024 * 1024) {
      throw const FormatException('账户图片合计不能超过 4 MB');
    }
    if (value.isEmpty) return;
    _checkPng(value);
  }

  void _checkPng(String value) {
    const invalid = FormatException('请使用 192 像素以内的 PNG 图片');
    if (value.length > 160000 || value.length % 4 != 0) throw invalid;
    final bytes = base64Decode(value);
    if (bytes.length < 57 || base64Encode(bytes) != value) throw invalid;
    final data = ByteData.sublistView(bytes);
    if (data.getUint32(0) != 0x89504e47 ||
        data.getUint32(4) != 0x0d0a1a0a ||
        data.getUint32(8) != 13 ||
        data.getUint32(12) != 0x49484452 ||
        data.getUint32(16) < 1 ||
        data.getUint32(16) > 192 ||
        data.getUint32(20) < 1 ||
        data.getUint32(20) > 192) {
      throw invalid;
    }
    // Skip complete chunks only. Disallow a second header or animation
    // control and require image data followed by a terminal IEND.
    var hasPixels = false;
    for (int at = 33; at + 12 <= bytes.length;) {
      final size = data.getUint32(at), tag = data.getUint32(at + 4);
      at += size + 12;
      if (tag == 0x49484452 || tag == 0x6163544c) throw invalid;
      if (tag == 0x49444154 && size > 0) hasPixels = true;
      if (tag == 0x49454e44) {
        if (!hasPixels || size != 0 || at != bytes.length) throw invalid;
        return;
      }
    }
    throw invalid;
  }

  Account? card(String key) => accounts.where((c) => c.id == key).firstOrNull;
  List<Account> get activeAccounts =>
      accounts.where((c) => !c.archived).toList();
  String nameOf(String key) => key.isEmpty ? '未绑定' : (card(key)?.name ?? '已归档');
  int? rate(String unit) => unit == 'CNY' ? 1000000 : rates[unit]?.micros;
  int? convert(int amount, String from, [String to = 'CNY']) {
    if (amount == 0 || from == to) return amount;
    if (rates[from]?.exactMicros == null && rates[to]?.exactMicros == null) {
      return _atRates(amount, from, to, rate(from), rate(to));
    }
    return _valuation(ExactMinor._whole(amount), from, to)?.rounded;
  }

  ExactMinor? _valuation(
    ExactMinor amount,
    String from,
    String to, {
    String? proposedCode,
    int? proposedPrice,
  }) {
    if (from == to || amount._n == BigInt.zero) return amount;
    ExactMinor? price(String code) {
      if (code == proposedCode) return ExactMinor._whole(proposedPrice!);
      final current = rate(code);
      if (current == null) return null;
      return rates[code]?.exactMicros ?? ExactMinor._whole(current);
    }

    final source = price(from), target = price(to);
    if (source == null || target == null) return null;
    return ExactMinor._reduced(
      amount._n * source._n * target._d * BigInt.from(10).pow(places(to)),
      amount._d * source._d * target._n * BigInt.from(10).pow(places(from)),
    );
  }

  int? _atRates(int amount, String from, String to, int? a, int? b) {
    if (from == to || amount == 0) return amount;
    if (a == null || b == null) return null;
    return _roundedRatio(
      BigInt.from(amount) * BigInt.from(a) * BigInt.from(10).pow(places(to)),
      BigInt.from(b) * BigInt.from(10).pow(places(from)),
    );
  }

  // Test the proposed quote or reporting currency without touching the
  // live map. Individually valid prices can overflow a large portfolio.
  bool canValue({
    String? reporting,
    String? unit,
    int? micros,
    Account? proposed,
    int? balanceAfter,
  }) {
    final target = reporting ?? base;
    if (!currencies.containsKey(target) ||
        (unit == null) != (micros == null) ||
        (unit != null && (unit == 'CNY' || !currencies.containsKey(unit))) ||
        micros != null && (micros < 1 || micros > maxUnits)) {
      return false;
    }
    int? price(String code) => code == unit ? micros : rate(code);
    final denominator = price(target);
    if (denominator == null || denominator <= 0) return false;
    int? projected(int raw, String source) => _valuation(
      ExactMinor._whole(raw),
      source,
      target,
      proposedCode: unit,
      proposedPrice: micros,
    )?.rounded;
    const limit = 0x3fffffffffffffff;
    try {
      int total = 0;
      bool include(int balance, Account account) {
        final code = account.unit;
        if (!currencies.containsKey(code)) return false;
        final value = _valuation(
          _exactBalance(account, balance),
          code,
          target,
          proposedCode: unit,
          proposedPrice: micros,
        )?.rounded;
        // Missing quotes are reported separately.
        if (value == null) return true;
        final magnitude = value.abs();
        if (magnitude < 0 || magnitude > limit - total) return false;
        total += magnitude;
        return true;
      }

      for (final account in accounts) {
        if (account.id == proposed?.id) continue;
        if (!include(balance(account.id), account)) return false;
      }
      if (proposed != null) {
        final next = proposed.track
            ? balanceAfter ??
                  (proposed.opening + (computeChanges()[proposed.id] ?? 0))
            : 0;
        if (!include(next, proposed)) return false;
      }
      // Check the quoted price of each pending payment and the largest
      // possible reporting window. Up to 13 monthly dates can land within
      // a 370-day chart. Divide before multiplying to avoid integer wrap.
      int upcoming = 0;
      for (final p in plans.values) {
        if (p.paused) continue;
        final interval = p.repeatInterval;
        int count = interval == 0
            ? 1
            : interval < 0
            ? 369 ~/ -interval + 1
            : 12 ~/ interval + 1;
        if (p.limit > 0) count = math.min(count, p.limit);
        final raw = p.settlementId == null
            ? p.raw
            : math.max(p.raw, p.lastInstalment);
        final amount =
            _valuation(
              ExactMinor._whole(raw),
              p.unit,
              'CNY',
              proposedCode: unit,
              proposedPrice: micros,
            )?.rounded ??
            p.fen;
        if (amount < 0 || amount > maxUnits * 100) return false;
        projected(amount, 'CNY');
        if (p.transfer) continue;
        if (amount > (limit - upcoming) ~/ count) return false;
        upcoming += amount * count;
      }
      projected(upcoming, 'CNY');
      if (unit == null || unit == target || target != base) {
        int flows = 0;
        final precise = FenTotal();
        final fallback = unit == target ? Quote(denominator, '', '') : null;
        var historical = ExactMinor._whole(0);
        for (final e in records.values) {
          if (target != 'CNY' && (e.counts || e.transfer)) {
            final posted = _postedAmount(e, target: target, fallback: fallback);
            if (posted != null) historical = historical._combine(posted);
          }
          if (!e.counts) continue;
          if (e.fen > limit - flows) return false;
          flows += e.fen;
          precise.add(e);
        }
        final largest = math.max(flows, precise.value);
        if (largest > limit || historical.rounded > limit) return false;
        for (final amount in [budget, weekBudget, ...caps.values, largest]) {
          projected(amount, 'CNY');
        }
      }
      return true;
    } on FormatException {
      return false;
    }
  }

  int inBase(int fen) => convert(fen, 'CNY', base) ?? fen;
  int postedInBase(int fen) =>
      _atRates(fen, 'CNY', base, 1000000, rate(base)) ?? fen;
  String showTotal(int fen, {bool compact = false}) {
    return displayUnits(inBase(fen), compact: compact);
  }

  String displayUnits(int n, {bool compact = false}) {
    return compact && (places(base) == 0 || n % 100 == 0)
        ? "${n < 0 ? '−' : ''}${symbolOf(base)}${rawUnits(n.abs(), places(base), group: true, compact: true)}"
        : cash(n, base);
  }

  int balance(String id) {
    final c = card(id);
    if (c == null || !c.track) return 0;
    return c.opening + (_balances ??= computeChanges())[id].orZero;
  }

  Map<String, int> computeChanges() {
    final map = <String, int>{};
    void add(String id, int value) {
      if (id.isNotEmpty) map[id] = (map[id] ?? 0) + value;
    }

    final tails = <String, ExactMinor>{}, corrected = <String>{};
    for (final e in records.values) {
      add(e.account, e.movement(e.account));
      if (e.correction) corrected.add(e.account);
      if (!e.transfer) continue;
      add(e.to, e.received);
      final exact = e.exactReceived;
      if (exact == null) continue;
      final tail = exact._shift(-e.received);
      tails[e.to] = tails[e.to]?._combine(tail) ?? tail;
    }
    _balanceTails = tails;
    _reconciled = corrected;
    return map;
  }

  ExactMinor _exactBalance(Account account, int balance) {
    if (!account.track) return ExactMinor._whole(0);
    // Opening and incoming sub-minor values originate exclusively from a
    // full v4 restore. A subsequent explicit balance reconciliation supersedes
    // these residues. Removing the correction restores the original valuation.
    if (_balanceTails == null) computeChanges();
    if (_reconciled!.contains(account.id)) return ExactMinor._whole(balance);
    final tail = _balanceTails![account.id];
    final start = account.exactOpening?._shift(-account.opening);
    final native = start?._shift(balance) ?? ExactMinor._whole(balance);
    return tail == null ? native : native._combine(tail);
  }

  ({int assets, int debts, Set<String> missing, int net}) position([
    String? currency,
  ]) {
    final missing = <String>{};
    var assets = ExactMinor._whole(0), debts = ExactMinor._whole(0);
    for (final c in accounts.where((c) => c.track && c.included)) {
      final value = _valuation(
        _exactBalance(c, balance(c.id)),
        c.unit,
        currency ?? base,
      );
      if (value == null) {
        missing.add(c.unit);
      } else if (value._n.isNegative) {
        debts = debts._combine(value, subtract: true);
      } else {
        assets = assets._combine(value);
      }
    }
    return (
      assets: assets.rounded,
      debts: debts.rounded,
      missing: missing,
      net: assets._combine(debts, subtract: true).rounded,
    );
  }

  // Reconciliation view: integer movements at six-decimal stored prices,
  // rounded per account. The portfolio view rounds after aggregation.
  ({int assets, int debts, Set<String> missing, int net}) postedPosition([
    String? currency,
  ]) {
    final missing = <String>{};
    int assets = 0, debts = 0;
    for (final c in accounts.where((c) => c.track && c.included)) {
      final value = _atRates(
        balance(c.id),
        c.unit,
        currency ?? base,
        rate(c.unit),
        rate(currency ?? base),
      );
      if (value == null) {
        missing.add(c.unit);
        continue;
      }
      if (value > 0) {
        assets += value;
      } else {
        debts -= value;
      }
    }
    return (
      assets: assets,
      debts: debts,
      missing: missing,
      net: assets - debts,
    );
  }

  Entry? correct(String id, int newBalance, {String reason = '余额调整'}) {
    final c = card(id);
    if (c == null || !c.track) throw const FormatException('该账户未跟踪余额');
    final diff = newBalance - balance(id);
    if (diff == 0) return null;
    return add(
      Entry(
        0,
        clockTime(),
        reason,
        convert(diff, c.unit) ?? 0,
        Kind.home,
        flow: Flow.adjustment,
        account: id,
        nativeAmount: diff,
        unit: c.unit,
      ),
    );
  }

  Entry transfer(
    String source,
    String dest,
    int raw, {
    int? received,
    int day = 0,
    String? time,
    String title = '账户转账',
    String note = '',
  }) {
    final from = card(source), to = card(dest);
    if (from == null || to == null || source == dest) {
      throw const FormatException('请选择不同的转出和转入账户');
    }
    final n = received ?? convert(raw, from.unit, to.unit);
    if (raw <= 0 || n == null || n <= 0) throw const FormatException('请填写到账金额');
    if (from.unit == to.unit && raw != n) {
      throw const FormatException('同币转账两端应一致');
    }
    return add(
      Entry(
        day,
        time ?? clockTime(),
        title,
        convert(raw, from.unit) ?? 0,
        Kind.train,
        flow: Flow.transfer,
        account: source,
        to: dest,
        unit: from.unit,
        targetUnit: to.unit,
        nativeAmount: raw,
        intoAmount: n,
        note: note,
      ),
    );
  }

  bool hasLinks(String id) =>
      records.values.any((e) => e.involves(id)) ||
      plans.values.any((e) => e.involves(id)) ||
      templates.any((t) => t.entry.involves(id));
}

extension on int? {
  int get orZero => this ?? 0;
}

extension PostingWithFees on LedgerBook {
  Entry? feeOf(Entry e) => !e.transfer
      ? null
      : records.values.where((f) => f.link == 'fee:${e.id}').firstOrNull;
  Entry postEntry(
    Entry next, {
    Entry? previous,
    int fee = 0,
    void Function(PostingUndo)? onEdit,
  }) {
    final e = _pricePosting(
      next.copy(id: previous?.id ?? (next.id.isEmpty ? newId() : next.id)),
      previous: previous,
    );
    if (previous != null &&
        (records[previous.id] ?? plans[previous.id]) != previous) {
      throw const FormatException('原记录已更改，请重新打开');
    }
    if (fee < 0 ||
        fee > maxUnits ||
        fee > 0 && (!e.transfer || e.planned || rate(e.unit) == null)) {
      throw const FormatException('请检查手续费与币种报价');
    }
    Entry commit(Entries before, Entries after) {
      _replacePostingBatch(before, after);
      if (previous != null) onEdit?.call(PostingUndo._(this, before, after));
      return e;
    }

    if (previous?.isRefund == true) throw const FormatException('请撤销退款后重记');
    if (previous != null && hasRefunds(previous)) {
      if (!compatiblePurchase(previous, e)) {
        throw const FormatException('金额、日期或类型变更前请先撤销退款');
      }
      final old = refundsOf(previous);
      final updated = [
        for (final r in old)
          r.copy(
            title: e.title,
            categoryId: e.categoryId,
            subtype: e.subtype,
            kind: e.kind,
            excludeBudget: e.excludeBudget,
          ),
      ];
      return commit([previous, ...old], [e, ...updated]);
    }
    final oldFee = previous == null ? null : feeOf(previous);
    String feeId() {
      if (oldFee != null) return oldFee.id;
      final candidate = newId();
      return candidate == e.id ? newId() : candidate;
    }

    final cost = fee == 0
        ? null
        : _pricePosting(
            Entry(
              e.day,
              e.time,
              '转账手续费',
              oldFee?.raw == fee && oldFee?.unit == e.unit
                  ? oldFee!.fen
                  : convert(fee, e.unit)!,
              Kind.home,
              id: feeId(),
              account:
                  e.settlementId != null &&
                      card(e.settlementId!)?.type.claim == true
                  ? e.to
                  : e.account,
              unit: e.unit,
              nativeAmount: fee,
              link: 'fee:${e.id}',
            ),
            previous: oldFee,
          );
    return commit([?previous, ?oldFee], [e, ?cost]);
  }

  Entries withdraw(Entry e, {bool blockAuto = true}) {
    if (e.link.startsWith('fee:') ||
        e.incomeLabels != null ||
        hasRefunds(e) ||
        (records[e.id] ?? plans[e.id]) != e) {
      return const [];
    }
    final fee = e.transfer && !e.planned ? feeOf(e) : null;
    if (fee != null) _detach(fee);
    _detach(e);
    if (blockAuto && e.occurrence.isNotEmpty) autoHolds.add(e.occurrence);
    return [e, ?fee];
  }

  bool reinstate(Entries rows) {
    if (rows.isEmpty) return false;
    try {
      _checkBatch(rows, historical: true);
    } on FormatException {
      return false;
    }
    for (final e in rows) {
      _insert(_freezeQuote(e));
    }
    return true;
  }
}

/// Monthly card totals are in the account's own minor units. Exclude loan
/// principal, transfers and balance corrections from income and expense.
class CardActivity {
  int _spent = 0, _earned = 0;
  Entry? _next;
  int _posted = 0, _pending = 0;
  final _history = <Entry>[], _bills = <Entry>[];
  int get postedCount => _posted;
  int get pendingCount => _pending;
  Iterable<Entry> get history => _history.take(5);
  Iterable<Entry> get bills => _bills.take(3);

  static bool _pendingExpense(Entry entry, int until) =>
      entry.planned && entry.intent == Flow.expense && entry.day <= until;

  // The journal is newest first. Only keep references to the handful of
  // receipts that can appear below a pass, in display order.
  void _visit(Entry entry, int until) {
    if (!entry.planned) {
      if (++_posted <= 5) _history.add(entry);
      return;
    }
    if (!_pendingExpense(entry, until)) return;
    _pending++;
    if (_bills.length == 3) _bills.removeLast();
    _bills.insert(0, entry);
  }

  int get spent => _spent;
  int get earned => _earned;
  Entry? get next => _next;
}

final _cardActivity =
    Expando<({int revision, DateTime day, Map<String, CardActivity> byId})>();

extension CardHistory on LedgerBook {
  int get cardBillEnd => dayOffset(DateTime(today.year, today.month + 2, 0));
  Entries pendingCardBills(Account card) {
    final until = cardBillEnd;
    return all.reversed
        .where(
          (e) => e.involves(card.id) && CardActivity._pendingExpense(e, until),
        )
        .toList();
  }

  CardActivity cardActivity(Account card) {
    final old = _cardActivity[this];
    if (old != null && old.revision == revision && old.day == today) {
      return old.byId[card.id] ?? CardActivity();
    }
    final period = Period.month.at(0);
    final values = <String, CardActivity>{
      for (final c in accounts) c.id: CardActivity(),
    };
    // all is newest first. A single scan leaves the earliest upcoming item
    // for each account without re-filtering the book on every frame.
    final until = cardBillEnd;
    for (final e in all) {
      final card = values[e.account];
      card?._visit(e, until);
      final recipient = e.to.isNotEmpty && e.account != e.to
          ? values[e.to]
          : null;
      recipient?._visit(e, until);
      if (e.planned) {
        if (e.settlementId != null) continue;
        card?._next = e;
        if (e.transfer) recipient?._next = e;
      } else if (e.counts && period.contains(e.day)) {
        if (card == null) continue;
        if (e.income) {
          card._earned += e.raw;
        } else {
          card._spent += e.raw;
        }
      }
    }
    _cardActivity[this] = (revision: revision, day: today, byId: values);
    return values[card.id] ?? CardActivity();
  }
}
