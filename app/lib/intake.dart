part of 'book.dart';

/// Interprets one user-supplied sentence. No disk writes, posting or network.
class IntakeDraft {
  const IntakeDraft({
    required this.amount,
    required this.day,
    required this.title,
    required this.account,
    required this.category,
    required this.income,
    this.clock,
    this.approximate = false,
    this.candidates = const [],
    this.items = const {},
    this.transcript,
    this.recognizedShop = false,
  });
  final int amount, day;
  final String title;
  final String? account, clock;
  final Category? category;
  final bool income;
  // A partial draft has no amount (zero) until the person fills it in.
  // Never persist the recognition text or alternative numbers.
  final List<int> candidates;
  final Map<int, IntakeDraft> items;
  final String? transcript;
  final bool approximate, recognizedShop;
  bool get incomplete => amount == 0;

  /// OCR never supplies posting instructions. Require a payment cue or a
  /// uniquely labelled amount and ignore order IDs, card numbers and totals.
  static IntakeDraft paymentImage(
    LedgerBook book,
    String raw, {
    bool review = false,
  }) {
    final lines = raw
        .split(RegExp(r'[\r\n]+'))
        .map(
          (v) => v
              .replaceAll(RegExp(r'[ \t]'), '')
              .replaceAll('：', ':')
              .replaceAll('。', '.')
              .replaceAll('￥', '¥'),
        )
        .where((s) => s.isNotEmpty)
        .toList();
    final text = lines.join('\n');
    if (RegExp(
      '退款|退回|转账|还款|已撤销|失败|待支付|待付款|支付中|付款中|未支付|收款成功|已收款|美元|日元|港币|USD|HKD|JPY|EUR|\\x24',
      caseSensitive: false,
    ).hasMatch(text)) {
      throw const FormatException('请手动确认交易类型');
    }
    final explicit = RegExp(
      r'(?:实际支付|实付金额|实付|支付金额|付款金额|扣款金额|实际付款)[:\s]*[-¥]*\s*(\d{1,8}(?:,\d{3})*(?:\.\d{1,2})?)(?![\d.])',
    );
    final currency = RegExp(r'(?:¥|-)\s*(\d{1,8}(?:,\d{3})*\.\d{2})(?![\d.])');
    final plain = RegExp(r'^(\d{1,8}\.\d{2})元?$', multiLine: true);
    final found = explicit.hasMatch(text)
        ? explicit
        : currency.hasMatch(text)
        ? currency
        : plain;
    final amounts = found
        .allMatches(text)
        .map((m) => parseAmount(m[1]!.replaceAll(',', '')))
        .toSet();
    final plausible = amounts
        .whereType<int>()
        .where((n) => n > 0 && n <= maxUnits)
        .toList();
    final trusted =
        found == explicit ||
        RegExp('支付成功|付款成功|交易成功|已支付|支付方式|交易时间|付款方式|已付款').hasMatch(text);
    final certain = trusted && amounts.length == 1 && plausible.length == 1;
    if (!certain && (!review || !trusted)) {
      throw const FormatException('没找到唯一实付金额');
    }
    final stamp = RegExp(
      r'(20\d\d)[年\-./](\d{1,2})[月\-./](\d{1,2})日?(?:\s*([01]?\d|2[0-3]):([0-5]\d))?',
    ).firstMatch(text);
    int day = 0;
    String? clock;
    if (stamp != null) {
      final date = parseDate(
        '${stamp[1]}-${stamp[2]!.padLeft(2, '0')}-${stamp[3]!.padLeft(2, '0')}',
      );
      if (date == null || date > 0) throw const FormatException('请核对截图日期');
      day = date;
      if (stamp[4] != null) clock = '${stamp[4]!.padLeft(2, '0')}:${stamp[5]}';
    }
    var merchant =
        RegExp(r'(?:商户全称|商户名称|商家名称|收款方|商家|商户)[:\s]*([^\n]{2,40})')
            .firstMatch(text)?[1] ??
        '';
    if (merchant.isEmpty) {
      for (final s in {
        ...book.merchantRules.keys,
        ...book.merchants.keys,
        ...book.shops.names,
        ...starterShopCategories.keys,
      }) {
        if (s.length > merchant.length && text.contains(s)) merchant = s;
      }
    }
    if (RegExp(r'\d{6,}|[¥:]|红包|支付方式|订单|交易时间').hasMatch(merchant)) {
      merchant = '';
    }
    final matches = book.usable
        .where(
          (c) =>
              PaymentReceipt.usable(c) &&
              c.name.isNotEmpty &&
              text.contains(c.name),
        )
        .toList();
    return IntakeDraft(
      amount: certain ? plausible.single : 0,
      candidates: certain ? const [] : plausible.take(6).toList(),
      day: day,
      title: merchant,
      category: book.suggestMerchant(merchant),
      account: matches.length == 1 ? matches.single.id : '',
      clock: clock,
      income: false,
    );
  }

  static const _digits = '零一二三四五六七八九';
  static String _spoken(String raw) {
    final text = raw.replaceAll('两', '二').replaceAll('〇', '零');
    if (!RegExp('[十百千万]').hasMatch(text)) {
      return text.split('').map((c) => _digits.indexOf(c)).join();
    }
    int result = 0, current = 0, digit = 0;
    const multipliers = {'十': 10, '百': 100, '千': 1000, '万': 10000};
    for (final c in text.split('')) {
      final m = multipliers[c];
      if (m == null) {
        digit = _digits.indexOf(c);
      } else if (m == 10000) {
        result += (current + digit) * m;
        current = 0;
        digit = 0;
      } else {
        current += (digit == 0 ? 1 : digit) * m;
        digit = 0;
      }
    }
    return (result + current + digit).toString();
  }

  /// An assistant may shorten the description, never change a payment.
  IntakeDraft refined(LedgerBook book, String sentence) {
    final other = IntakeDraft.parse(book, sentence);
    if (recognizedShop && other.title != title) return this;
    if (other.amount != amount ||
        other.income != income ||
        other.account != account ||
        other.day != day ||
        other.title.isEmpty ||
        other.title.length > title.length) {
      return this;
    }
    return IntakeDraft(
      amount: amount,
      day: day,
      title: other.title,
      account: account,
      category: category ?? other.category,
      income: income,
      clock: clock,
      approximate: approximate,
      recognizedShop: recognizedShop,
      transcript: transcript,
    );
  }

  // Small models can copy an example or invent a plausible merchant. They
  // may only point to a span in this utterance, never choose an amount.
  IntakeDraft? suggestedTitle(LedgerBook book, String reply) {
    final phrase = transcript;
    if (phrase == null || recognizedShop || income || reply.length > 60) {
      return null;
    }
    final word = reply.trim().replaceAll(RegExp(r'^[「“"]|[」”。"]$'), '');
    if (word.length < 2 ||
        word.length > 16 ||
        word == title ||
        !phrase.toLowerCase().contains(word.toLowerCase()) ||
        RegExp(
          r'[\d¥￥]|今天|昨天|前天|晚上|下午|花了|买了|付款|支付宝|微信|银行|实付|[一二三四五六七八九十百千万](块|元|点|毛)',
        ).hasMatch(word)) {
      return null;
    }
    final parsed = IntakeDraft.parse(book, '$word 1元');
    if (parsed.amount != 100 ||
        parsed.income ||
        parsed.account != null ||
        parsed.day != 0 ||
        parsed.clock != null ||
        parsed.title.isEmpty) {
      return null;
    }
    return IntakeDraft(
      amount: amount,
      day: day,
      clock: clock,
      title: parsed.title,
      account: account,
      category: category ?? parsed.category,
      income: income,
      approximate: approximate,
      transcript: phrase,
      candidates: candidates,
      recognizedShop: parsed.recognizedShop,
    );
  }

  // Attach a label only when *every* clause independently parses and
  // agrees with the corresponding candidate. Never combine two purchases.
  static Map<int, IntakeDraft> _items(
    LedgerBook book,
    String input,
    List<int> prices,
  ) {
    if (prices.length < 2 ||
        RegExp('原价|实际|折扣|优惠|不是|不对|说错|减免|合计|到账|收入|工资').hasMatch(input)) {
      return const {};
    }
    final end = RegExp(
      r'((?:块钱?|元)(?:[0-9零〇一二两三四五六七八九]{1,2}毛?)?)(?:[，、,。]|然后|还|又|和)*',
    );
    final parts = <String>[];
    var i = 0;
    for (final m in end.allMatches(input)) {
      final stop = m.start + m[1]!.length;
      parts.add(input.substring(i, stop));
      i = m.end;
    }
    if (input.substring(i).trim().isNotEmpty) parts.add(input.substring(i));
    if (parts.length != prices.length) return const {};
    final items = <int, IntakeDraft>{};
    try {
      for (final (idx, line) in parts.indexed) {
        final item = IntakeDraft.parse(book, line);
        if (item.amount != prices[idx] ||
            item.title.isEmpty ||
            item.income ||
            item.title.length > 8 ||
            item.category == null) {
          return const {};
        }
        items[item.amount] = item;
      }
    } on FormatException {
      return const {};
    }
    return Map.unmodifiable(items);
  }

  /// Speech and image drafts share saved merchant rules and visible categories.
  static Category? categoryHint(
    LedgerBook book,
    String suggested, {
    required bool income,
    String original = '',
  }) {
    Category? category = book.suggestMerchant(suggested, income: income);
    if (category == null && !book.merchantRules.containsKey(suggested)) {
      for (final c in book.categories) {
        if (c.income == income &&
            !c.hidden &&
            c.name.length > 1 &&
            (original.isEmpty ? suggested : original).contains(c.name) &&
            book.category(c.parent)?.hidden != true) {
          category = c;
          break;
        }
      }
      for (final word in hints.entries) {
        if (category != null) break;
        if (original.contains(word.key) || suggested.contains(word.key)) {
          final c = book.category(word.value);
          if (c != null && !c.hidden && c.income == income) category = c;
        }
      }
    }
    return category;
  }

  static const hints = <String, String>{
    '早餐': 'food',
    '早饭': 'food',
    '午饭': 'food',
    '午餐': 'food',
    '晚餐': 'food',
    '晚饭': 'food',
    '外卖': 'food',
    '吃饭': 'food',
    '咖啡': 'coffee',
    '奶茶': 'coffee',
    '骑车': 'train',
    '打车': 'train',
    '打了个车': 'train',
    '点外卖': 'food',
    '餐厅': 'food',
    '面馆': 'food',
    '拌面': 'food',
    '生鲜': 'daily',
    '汉堡': 'food',
    '牛肉面': 'food',
    '地铁': 'train',
    '公交': 'train',
    '交通': 'train',
    '出租车': 'train',
    '超市': 'market',
    '购物': 'market',
    '房租': 'home',
    '话费': 'phone',
    '电影': 'music',
    '工资': 'pay',
    '奖金': 'bonus',
  };
  static IntakeDraft parse(
    LedgerBook book,
    String input, {
    bool review = false,
  }) {
    var text = input.trim().replaceAll(RegExp(r'\s+'), '').replaceAll('，', ',');
    if (text.isEmpty || text.length > 280) {
      throw const FormatException('请说一笔收支');
    }
    if (RegExp(
      '退款|退回|退了|报销|借出|借款|垫付|还款|还信用卡|转账|转给|美元|港币|日元|欧元|美金|英镑|美刀|明天|后天|上周|上个|[0-9]月|[0-9]号|[0-9]日',
    ).hasMatch(text)) {
      throw const FormatException('这笔请手动填写');
    }
    text = text
        .replaceAll('我今天在', '今天在')
        .replaceAll(
          RegExp(r'嗯+|呃+|然后|就是说|帮我记(?:一笔|一下|个账)?|帮忙记一下|记一下|刚刚|刚才'),
          '',
        );
    text = text
        .replaceAll('昨晚', '昨天晚上')
        .replaceAll('昨夜', '昨天晚上')
        .replaceAll('昨早', '昨天早上')
        .replaceAll('今早', '今天早上')
        .replaceAll('今晚', '今天晚上')
        .replaceAll('前晚', '前天晚上');
    final days = RegExp('前天|昨天|今天').allMatches(text).toList();
    if (days.length > 1) throw const FormatException('请确认日期');
    final day = text.contains('前天')
        ? -2
        : text.contains('昨天')
        ? -1
        : 0;
    text = text.replaceAll(RegExp('前天|昨天|今天'), '');
    final timing = _SpeechClock.read(text);
    text = timing.rest;
    // Counted objects are not prices. Remove the whole quantity, not the
    // trailing 一 in 十一杯. Never strip monetary units.
    text = text.replaceAll(
      RegExp(r'[0-9零〇一二两三四五六七八九十百]+(?:杯|份|碗|瓶|趟|顿|盒|件|张|个人|公里|小时|袋|单|个(?!月))'),
      '',
    );
    text = text
        .replaceFirst(RegExp('^我(?:呢|啊|在)?'), '')
        .replaceFirst(RegExp(r'(?:吧|啊|呢|呀|了|左右|[。！!，,])+$'), '');
    text = text.replaceAll(
      RegExp(r'帮我|记一笔|一共|一杯|一份|一顿|一趟|一盒|一碗|一下|花掉了|(?<!实际)花了'),
      '',
    );
    final income = RegExp('工资|收入|奖金|挣了|收到|到账|赚了').hasMatch(text);
    final cards = book.usable
        .where((a) => a.unit == 'CNY' && !a.type.receivableOrDebt)
        .toList();
    const aliases = {
      '招行': '招商银行',
      '工行': '工商银行',
      '建行': '建设银行',
      '农行': '农业银行',
      '中行': '中国银行',
      '交行': '交通银行',
    };
    final hits = <String>{};
    for (final a in cards) {
      final words = {
        a.name,
        if (a.name.contains('微信')) '微信',
        if (a.name.contains('支付宝')) '支付宝',
        for (final x in aliases.entries)
          if (a.name.contains(x.value) || a.name.contains(x.key)) x.key,
      };
      for (final word in words) {
        if (word.isNotEmpty && text.contains(word)) hits.add(word);
      }
    }
    final ordered = hits.toList()..sort((a, b) => b.length.compareTo(a.length));
    String? card;
    if (ordered.isNotEmpty) {
      final key = ordered.first;
      final matches = cards
          .where(
            (a) => a.name.contains(key) || a.name.contains(aliases[key] ?? key),
          )
          .toList();
      card = matches.length == 1 ? matches.single.id : '';
      text = text.replaceAll(
        RegExp('(?:使用|用)?${RegExp.escape(key)}(?:支付|付款|卡)?'),
        ' ',
      );
      if (ordered.any((w) => text.contains(w))) {
        throw const FormatException('请只说一个付款账户');
      }
    } else if (RegExp('银行卡|银行|信用卡|招行|工行|农行|建行|微信|支付宝|现金|储蓄卡').hasMatch(text)) {
      card = '';
      text = text.replaceAll(
        RegExp('用?(微信|支付宝|现金|招行|工行|建行|农行|信用卡|银行卡|储蓄卡)(支付|付款|卡)?'),
        ' ',
      );
    }
    final names = {
      ...book.merchantRules.keys,
      ...book.merchants.keys,
      ...book.shops.names,
      ...starterShopCategories.keys,
    };
    String shop = '';
    final lowerText = text.toLowerCase();
    for (final n in names) {
      if (n.length > shop.length && lowerText.contains(n.toLowerCase())) {
        shop = n;
      }
    }
    if (shop.isNotEmpty) {
      text = text.replaceFirst(
        RegExp(RegExp.escape(shop), caseSensitive: false),
        ' ',
      );
    }
    if (shop.isEmpty) {
      for (final alt in const {
        '瑞幸': '瑞幸咖啡',
        '库迪': '库迪咖啡',
        '滴滴': '滴滴出行',
        'kfc': '肯德基',
        '麦记': '麦当劳',
        '肯德鸡': '肯德基',
        '瑞信咖啡': '瑞幸咖啡',
        'luckin': '瑞幸咖啡',
        'starbucks': '星巴克',
      }.entries) {
        if (lowerText.contains(alt.key) && names.contains(alt.value)) {
          shop = alt.value;
          text = text.replaceFirst(RegExp(alt.key, caseSensitive: false), ' ');
          break;
        }
      }
    }
    final original = text;
    text = text.replaceAll(RegExp('(?:实付|实际花了|实际付款|实际付了|实际支付了?)'), '实付');
    final vague = RegExp(
      r'(?:[百千万][一二两三四五六七八九](?![零〇一二两三四五六七八九十百千万])|[二三四五六七八九两]{2}[十百千]|[0-9一二两三四五六七八九十百千万]+(?:块|元)?多(?:块|元)|[十百千]几|几十|好几|[一二两三四五六七八九十0-9]+块多)',
    ).hasMatch(text);
    text = text.replaceAllMapped(
      RegExp(r'[二两三四五六七八九]{2}[十百千]|[十百千]几|几十'),
      (m) => ' ',
    );
    text = text
        .replaceAllMapped(RegExp('[零〇一二两三四五六七八九十百千万]+'), (m) => _spoken(m[0]!))
        .replaceAllMapped(
          RegExp(r'(\d+)(?:块钱?|元|点)(\d{1,2})(?:角|毛)?(?!\d)'),
          (m) => '${m[1]}.${m[2]}',
        )
        .replaceAllMapped(
          RegExp(r'(\d+)毛(\d)?'),
          (m) => '0.${m[1]}${m[2] ?? ""}',
        );
    final explicit = RegExp(
      r'(?:实付|实际支付|实际付款|实际花了|合计支付|合计)[:：¥￥]*(\d+(?:\.\d+)?)',
    ).allMatches(text).toList();
    final amounts = RegExp(r'\d+(?:\.\d+)?').allMatches(text).toList();
    final number = explicit.length == 1
        ? explicit.single[1]
        : amounts.length == 1
        ? amounts.single[0]
        : null;
    final price = number == null || vague ? null : parseAmount(number);
    final valid = price != null && price > 0 && price <= maxUnits;
    if (!valid && !review) {
      throw const FormatException('请确认一笔实付金额');
    }
    final label = text
        .replaceAll(
          RegExp(
            r'\s+|\d+(?:\.\d+)?|[。,.，、¥￥:：]|帮我|记一笔|花费|消费|买了杯|买了|花了|支付|实际付款|实付|原价|优惠|块钱?|元|收到了?|付款|收入|支出|付了|在',
          ),
          '',
        )
        .trim();
    var suggested = !valid && amounts.length > 1
        ? ''
        : shop.isNotEmpty
        ? shop
        : label
              .replaceFirst(
                RegExp(r'^(?:买了?个?|那个|这个|刚|花了|点了?份?|付了|在|呢|我)+'),
                '',
              )
              .replaceFirst(
                RegExp(r'(?:一共|实际|总共|合计|花|用了|元|块|钱|毛|呢|啊|吧|了)+$'),
                '',
              );
    if (suggested.length > 60) {
      if (!review) throw const FormatException('请精简商家名称');
      suggested = '';
    }
    var category = categoryHint(
      book,
      suggested,
      income: income,
      original: original,
    );
    if (!valid && amounts.length > 1) category = null;
    final choices = valid || vague
        ? const <int>[]
        : amounts
              .map((m) => parseAmount(m[0]!))
              .whereType<int>()
              .where((n) => n > 0 && n <= maxUnits)
              .toSet()
              .take(6)
              .toList();
    return IntakeDraft(
      amount: valid ? price : 0,
      transcript: review ? input : null,
      recognizedShop: shop.isNotEmpty && suggested.isNotEmpty,
      clock: timing.clock,
      approximate: timing.approximate,
      candidates: choices,
      items: !valid && choices.length == amounts.length
          ? _items(book, input, choices)
          : const {},
      day: day,
      title: suggested,
      account: card,
      category: category,
      income: income,
    );
  }
}

/// Extract times before normalising Chinese numerals, so “十一点多”
/// cannot compete with “五十二块九”. A bare “九点五元” is still money.
class _SpeechClock {
  const _SpeechClock(this.rest, this.clock, this.approximate);
  final String rest;
  final String? clock;
  final bool approximate;
  static const _num = r'[0-9零〇一二两三四五六七八九十]+';
  static final _part = RegExp(r'凌晨|清晨|早上|上午|中午|下午|傍晚|晚上|夜里|夜间');
  static final _time = RegExp(
    '($_num)(?:[:：]([0-5][0-9])|点(?:(半|一刻|三刻|多钟?|钟|左右)|($_num)分(?!钱)|(?=[^0-9零〇一二两三四五六七八九十元块]|\$)))',
  );
  static int _read(String s) =>
      int.tryParse(s) ?? int.tryParse(IntakeDraft._spoken(s)) ?? -1;

  static _SpeechClock read(String text) {
    String? clock;
    var approximate = false;
    final period = _part.firstMatch(text)?[0];
    final result = text.replaceAllMapped(_time, (m) {
      if (clock != null) throw const FormatException('请确认时间');
      var hour = _read(m[1]!);
      final minute = m[2] != null
          ? _read(m[2]!)
          : m[4] != null
          ? _read(m[4]!)
          : switch (m[3]) {
              '半' => 30,
              '一刻' => 15,
              '三刻' => 45,
              _ => 0,
            };
      if (hour < 0 || hour > 23 || minute < 0 || minute > 59) {
        throw const FormatException('请确认时间');
      }
      if (hour >= 1 &&
          hour < 12 &&
          (const {'下午', '晚上', '夜里', '夜间', '傍晚'}.contains(period) ||
              period == '中午' && hour < 6)) {
        hour += 12;
      }
      if (hour == 12 && period == '凌晨') hour = 0;
      approximate = const {'多', '多钟', '左右'}.contains(m[3]);
      clock =
          '${hour.toString().padLeft(2, "0")}:${minute.toString().padLeft(2, "0")}';
      return ' ';
    });
    return _SpeechClock(
      result
          .replaceAll(_part, '')
          .replaceAll(RegExp(r'左右|呢|大概|差不多'), '')
          .trim(),
      clock,
      approximate,
    );
  }
}
