part of 'book.dart';

/// A local suggestion only. No source screenshot, OCR text or order ID is
/// retained. Missing values stay editable and never authorize posting.
class ReceiptScan {
  const ReceiptScan._(
    this.draft, {
    required this.hasDate,
    required this.inferredYear,
    required this.uncertainFlow,
    this.warning,
  });

  final IntakeDraft draft;
  final bool hasDate, inferredYear, uncertainFlow;
  bool get hasTime => draft.clock != null;
  final String? warning;

  ReceiptScan withTitle(LedgerBook book, String title, {Category? category}) {
    final chosen =
        category ??
        book.suggestMerchant(title, income: draft.income) ??
        draft.category;
    return ReceiptScan._(
      IntakeDraft(
        amount: draft.amount,
        day: draft.day,
        title: title,
        account: draft.account,
        category: chosen?.income == draft.income ? chosen : draft.category,
        income: draft.income,
        clock: draft.clock,
        approximate: draft.approximate,
        candidates: draft.candidates,
      ),
      hasDate: hasDate,
      inferredYear: inferredYear,
      uncertainFlow: uncertainFlow,
      warning: warning,
    );
  }

  static List<ReceiptScan> parse(LedgerBook book, String text) => [
    for (final hit in blocks(book, text)) hit.scan,
  ];

  // Keep snippets only for this pass. Never attach a raw screenshot transcript
  // to a draft or store it alongside the resulting entry.
  static Iterable<({String text, ReceiptScan scan})> blocks(
    LedgerBook book,
    String text,
  ) sync* {
    if (text.trim().isEmpty || text.length > 65536) return;
    final reader = _PaymentImage(book);
    for (final block in reader.split(text)) {
      final scan = reader.read(block);
      if (scan != null) yield (text: block.join('\n'), scan: scan);
    }
  }
}

typedef _ScanAmount = ({int value, String sign, int rank, int line});
typedef _ScanDate = ({int? day, bool inferred, String? clock, bool invalid});

class _PaymentImage {
  _PaymentImage(this.book);
  final LedgerBook book;
  bool ledger = false;

  static final _label = RegExp(
    '实际支付|实际付款|实付金额|实付|支付金额|付款金额|扣款金额|收款金额|实收金额|实际到账|到账金额',
  );
  static final _settled = RegExp('实际支付|实际付款|实付(?:金额)?|实收金额|实际到账');
  static final _payment = RegExp('支付成功|付款成功|已付款|已支付|扣款成功|消费成功');
  static final _credit = RegExp('收款成功|已收款|收款金额|实收金额|实际到账|到账金额|已到账');
  static final _status = RegExp('(?:支付|付款|收款|交易|扣款|消费)(?:成功|失败)');
  static final _context = RegExp('账单详情|微信支付凭证|支付方式|交易时间|支付时间|付款时间|付款方式|交易成功');
  static final _unsafe = RegExp(
    '退款|退回|退还|撤销|失败|待支付|待付款|支付中|付款中|未支付|未付款|已取消|交易关闭|已关闭|已退|还款',
  );
  static final _transfer = RegExp('转账|转帐|转入|转出|提现|充值到账');
  static final _currency = RegExp(
    r'美元|日元|港[币元]|韩[币元]|台币|英镑|欧元|澳元|加元|泰铢|[\x24€£₩]|'
    r'USD|HKD|JPY|EUR|GBP|CAD|AUD|KRW|TWD|THB|SGD|MYR|BTC|USDT',
    caseSensitive: false,
  );
  static final _deduction = RegExp(
    '原价|优惠|折扣|折后|活动红包|红包抵扣|减免|立减|已减|满减|抵扣|汇率|手续费|订单金额|商品金额|节省|返现|总计|合计|小计',
  );
  static final _serial = RegExp(
    '单号|订单号|流水号|交易编号|商家编号|商户号|凭证号|到账后余额|可用余额|账户余额|余额[:¥]',
  );
  static final _promotion = RegExp(
    '支付有福利|支付后福利|更多福利|立即领取|立即抢|立即购|限时抢|猜你喜欢|账单管理|再来一单|广告|点击给商家对账',
  );
  static final _titleNoise = RegExp(
    '订单|优惠|返现|红包抵扣|活动红包|金额|时间|当前状态|交易状态|实付|实收|实际付款|实际到账|支付|到账|方式|收款方|'
    '付款方|收单机构|清算机构|商户|商家|商品|服务商|交易成功|账单|帮助中心|知识星光|'
    '人情往来|人情来往|餐饮美食|日用百货|收支|总计|合计|搜索|筛选|全部|待评价|服务中|反馈|投诉|完成|'
    '中国移动|中国电信|中国联通|运营商|WLAN|中国广电|'
    r'^(?:其他|余额宝?|花呗|零钱通?|银行卡|本月|统计|更多|交易|支出|收入|收款|付款|GO|WiFi)$',
  );
  static final _stamp = RegExp(
    r'(?<![\d./-])(?:(20\d{2})[年./-])?(\d{1,2})(?:月|[-/])(\d{1,2})[日号]?(?!\d)',
  );
  static final _time = RegExp(
    r'(?<!\d)(凌晨|上午|下午|中午|晚上)?\s*([01]?\d|2[0-3]):([0-5]\d)(?::[0-5]\d)?(?![\d:])',
  );
  static final _datedField = RegExp('支付时间|交易时间|付款时间|收款时间|到账时间');
  static final _method = RegExp('支付方式|付款方式|交易方式|扣款方式');
  static final _signPrice = RegExp(
    r'(?<![\d.])[+-]\s*¥?\s*\d+(?:,\d{3})*(?:\.\d{1,2})?(?![\d.,:/月日号])',
  );
  static final _price = RegExp(
    r'(?<![\d.,:/-])([+-]?)\s*(¥|人民币|CNY)?\s*((?:\d{1,3}(?:,\d{3})+|\d{1,9})(?:\.\d{1,2})?)(元|人民币)?(?![\d.,:/年月日号])',
  );

  String _normalize(String s) => s
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAllMapped(
        RegExp('[０-９]'),
        (m) => (m[0]!.codeUnitAt(0) - 0xff10).toString(),
      )
      .replaceAll(RegExp('[−–—﹣－]'), '-')
      .replaceAll('＋', '+')
      .replaceAll('：', ':')
      .replaceAll('￥', '¥')
      .replaceAll('（', '(')
      .replaceAll('）', ')')
      .replaceAll('，', ',')
      .replaceFirstMapped(
        RegExp(r'(20\d{2})\.(\d{1,2})\.(\d{1,2})(?!\d)'),
        (m) => [m[1], m[2], m[3]].join('-'),
      )
      // Adjacent date/time columns are sometimes read as "07-1408:33".
      .replaceAllMapped(
        RegExp(
          r'(?<!\d)((?:20\d\d[-/])?(?:0[1-9]|1[0-2])[-/](?:0[1-9]|[12]\d|3[01]))((?:[01]\d|2[0-3]):[0-5]\d)',
        ),
        (m) => '${m[1]} ${m[2]}',
      )
      .replaceAll('支付有优惠', '')
      .replaceAll(RegExp(r'(?<=\d)[。．](?=\d)'), '.')
      .replaceAll(RegExp(r'(?<=[\u4e00-\u9fff])\s+(?=[\u4e00-\u9fff])'), '')
      .replaceAllMapped(RegExp(r'\s*([.:¥年月])\s*'), (m) => m[1]!)
      .trim();

  // Notifications place the date above a receipt. A journal prints it
  // below the signed price. Split before extracting amounts, never use a
  // currency symbol alone as a boundary.
  Iterable<List<String>> split(String text) sync* {
    final lines = <String>[];
    var summary = false;
    for (final raw in text.split(RegExp(r'[\r\n]+'))) {
      var s = _normalize(raw);
      if (s.isEmpty) continue;
      if (summary) {
        summary = false;
        if (RegExp(r'^¥?\d[.,0-9]*元?$').hasMatch(s)) continue;
      }
      final ad = _promotion.firstMatch(s);
      if (ad != null) {
        s = s.substring(0, ad.start).trim();
        if (s.isNotEmpty) lines.add(s);
        break;
      }
      if (RegExp(r'^(?:本月|上月|本周|月账单|支出|收入|总支出|总收入)(?:\s|¥|[:0-9]|$)')
              .hasMatch(s) ||
          s.endsWith('月账单')) {
        summary = RegExp(r'^(?:总支出|总收入|支出|收入):?$').hasMatch(s);
        continue;
      }
      lines.add(s);
    }
    if (lines.isEmpty) return;
    List<int> rows(RegExp exp) => [
      for (var i = 0; i < lines.length; i++)
        if (exp.hasMatch(lines[i]) && !_deduction.hasMatch(lines[i])) i,
    ];
    final dividerCount = lines.where((s) => s.contains('查看账单详情')).length;
    if (dividerCount >= 2) {
      var start = 0;
      for (final (i, s) in lines.indexed) {
        if (s.contains('查看账单详情')) {
          if (i > start) yield lines.sublist(start, i + 1);
          start = i + 1;
        }
      }
      if (start < lines.length) yield lines.sublist(start);
      return;
    }
    final dates = rows(_stamp);
    final labels = rows(_label);
    final statuses = rows(_status);
    final signed = rows(_signPrice);
    ledger =
        signed.length >= 2 &&
        statuses.isEmpty &&
        labels.isEmpty &&
        (dates.isNotEmpty || lines.any(RegExp('账单|红包|待评价|人情往来|人情来往').hasMatch));
    // A single receipt can show both 付款金额 and 实际支付. Splitting on
    // those labels alone would turn the crossed-out price into a purchase.
    final repeatedLabels =
        labels.length >= 2 &&
        (dates.length >= 2 ||
            {for (final i in labels) _label.firstMatch(lines[i])![0]}.length ==
                1);
    final marks = statuses.length >= 2
        ? statuses
        : repeatedLabels
        ? labels
        : ledger
        ? signed
        : const <int>[];
    if (marks.length < 2) {
      yield lines;
      return;
    }
    final cuts = <int>[0];
    var dateIndex = 0;
    for (var i = 1; i < marks.length; i++) {
      final prev = marks[i - 1], next = marks[i];
      while (dateIndex < dates.length && dates[dateIndex] <= prev) {
        dateIndex++;
      }
      if (dateIndex < dates.length && dates[dateIndex] <= next) {
        final middle = dates[dateIndex];
        final bottom =
            dates.first > marks.first &&
            (ledger || _datedField.hasMatch(lines[middle]));
        var cut = bottom ? middle + 1 : middle;
        if (bottom && cut < next && _time.hasMatch(lines[cut])) cut++;
        cuts.add(math.min(next, cut));
      } else if (!ledger || lines[next].indexOf(_signPrice) > 0) {
        cuts.add(next);
      } else if (ledger && next > prev + 1) {
        cuts.add(next - 1);
      }
    }
    cuts.add(lines.length);
    for (var i = 1; i < cuts.length; i++) {
      yield lines.sublist(cuts[i - 1], cuts[i]);
    }
  }

  _ScanDate _when(List<String> lines) {
    final timeIndex = lines.indexWhere(_datedField.hasMatch);
    final dateIndex = lines.indexWhere(_stamp.hasMatch);
    final index = timeIndex >= 0 ? timeIndex : dateIndex;
    if (index < 0) {
      return (day: null, inferred: false, clock: null, invalid: false);
    }
    final snippet = lines.skip(index).take(3).join(' ');
    final d = _stamp.firstMatch(snippet);
    int? day;
    if (d != null) {
      final month = int.parse(d[2]!);
      final date = int.parse(d[3]!);
      var year = int.tryParse(d[1] ?? '') ?? today.year;
      if (d[1] == null &&
          (month > today.month || month == today.month && date > today.day)) {
        year--;
      }
      day = parseDate('$year-${two(month)}-${two(date)}');
      if (day != null && day > 0) day = null;
    }
    final t = _time.firstMatch(snippet);
    String? clock;
    if (t != null) {
      var hour = int.parse(t[2]!);
      if (const {'下午', '晚上', '中午'}.contains(t[1]) && hour < 12) hour += 12;
      if ((t[1] == '上午' || t[1] == '凌晨') && hour == 12) hour = 0;
      clock = '${two(hour)}:${t[3]}';
    }
    return (
      day: day,
      inferred: day != null && d?[1] == null,
      clock: clock,
      invalid: day == null && d != null,
    );
  }

  Iterable<_ScanAmount> _amounts(List<String> lines) sync* {
    // OCR may put a label and its value on separate lines. Preserve that
    // relation for amounts to exclude as well as for the actual payment.
    var context = 0;
    for (var i = 0; i < lines.length; i++) {
      var s = lines[i];
      final label = _settled.firstMatch(s) ?? _label.firstMatch(s);
      final heading = _payment.hasMatch(s) || _credit.hasMatch(s);
      final previous = context;
      context = 0;
      if (label != null) {
        s = s
            .substring(label.end)
            .replaceFirst(RegExp(r'^[:\s]+'), '')
            .split(_deduction)
            .first
            .split(_serial)
            .first;
      } else if (_deduction.hasMatch(s) ||
          _serial.hasMatch(s) ||
          _method.hasMatch(s) ||
          _datedField.hasMatch(s)) {
        if (!RegExp(r'\d').hasMatch(s)) context = -1;
        continue;
      }
      final priority = label == null
          ? 4
          : _settled.hasMatch(label[0]!)
          ? 6
          : 5;
      if (label != null || heading) context = priority;
      s = s.replaceAll(_time, '').replaceAll(_stamp, '').trim();
      // A yuan glyph is often returned as a star or 关. Only mend split
      // cents when the complete line has the shape of a payment amount.
      s = s.replaceFirst(RegExp(r'^[*关羊]\s*(?=\d)'), '');
      s = s.replaceFirstMapped(
        RegExp(r'^([+-]?¥?\d{1,8})\s+(\d{2})$'),
        (m) => '${m[1]}.${m[2]}',
      );
      for (final m in _price.allMatches(s)) {
        final amount = parseAmount(m[3]!.replaceAll(',', ''));
        if (amount == null || amount <= 0) continue;
        final sign = m[1]!;
        final isolated = s == m[0]!.trim();
        if (previous < 0 && isolated && label == null) continue;
        final explicit = label != null || previous >= 5 && isolated;
        final prominent = heading || previous == 4 && isolated;
        final marked = sign.isNotEmpty || m[2] != null || m[4] != null;
        if (!marked &&
            !explicit &&
            !(isolated && m[3]!.contains('.')) &&
            !(prominent && m[3]!.length <= 5)) {
          continue;
        }
        if (sign.isNotEmpty &&
            !m[3]!.contains('.') &&
            !isolated &&
            m[2] == null &&
            m[4] == null &&
            m.start > 0 &&
            s[m.start - 1] != ' ') {
          continue;
        }
        final rank = explicit
            ? label == null
                  ? previous
                  : priority
            : prominent
            ? 4
            : sign.isNotEmpty || isolated
            ? 3
            : 2;
        context = 0;
        yield (value: amount, sign: sign, rank: rank, line: i);
      }
    }
  }

  String _name(List<String> lines, int idx) {
    String clean(String raw) {
      if (RegExp(r'\d{5,}').hasMatch(raw)) return '';
      final s = raw
          .replaceAllMapped(
            _price,
            (m) =>
                m[1]!.isNotEmpty ||
                    m[2] != null ||
                    m[4] != null ||
                    m[3]!.contains('.')
                ? ''
                : m[0]!,
          )
          .replaceAll(_time, '')
          .replaceAll(_stamp, '')
          .replaceFirst(RegExp(r'^(?:[Oo0●○]\s+|[:>·\s]+)'), '')
          .replaceAll(' )', ')')
          .trim();
      if (s.length < 2 ||
          s.length > 48 ||
          _titleNoise.hasMatch(s) ||
          RegExp(r'[\[\]{}=]').hasMatch(s) ||
          _serial.hasMatch(s) ||
          _deduction.hasMatch(s) ||
          RegExp(r'[:¥@/]').hasMatch(s) ||
          !RegExp(r'[a-zA-Z\u3400-\u9fff\uac00-\ud7a3]{2}').hasMatch(s)) {
        return '';
      }
      return s;
    }

    final field = RegExp(r'^(?:商户名称|商家名称|商户全称|收款方(?!全称)|商家|商户(?!主体))[:\s]*');
    for (final (i, s) in lines.indexed) {
      if (!field.hasMatch(s)) continue;
      final name = s.replaceFirst(field, '');
      final merchant = clean(
        name.isNotEmpty ? name : lines.elementAtOrNull(i + 1) ?? '',
      );
      if (merchant.isNotEmpty) return merchant;
    }
    // Latin legal names can survive when the screen's main title uses
    // an unsupported script. Never keep a damaged mixed-script identifier.
    for (final s in lines) {
      if (!RegExp(r'^商.{0,3}(?:全称|主体)').hasMatch(s)) continue;
      final match = RegExp(r'\b([A-Za-z]{3,}(?: [A-Za-z]{2,}){1,5})$')
          .firstMatch(s);
      if (match != null) return match[1]!;
    }
    if (idx < 0) return '';
    for (final offset in [0, -1, 1, -2, 2, -3, 3]) {
      final index = idx + offset;
      if (index < 0 || index >= lines.length) continue;
      final candidate = lines[index];
      if (index > 0 && _method.hasMatch(lines[index - 1]) ||
          _time.hasMatch(candidate) ||
          _stamp.hasMatch(candidate) ||
          RegExp(r'银行|信用卡|储蓄卡|^.{1,3}网通').hasMatch(candidate)) {
        continue;
      }
      final title = clean(candidate);
      if (title.isNotEmpty) return title;
    }
    return '';
  }

  String _account(List<String> lines) {
    final index = lines.indexWhere(_method.hasMatch);
    if (index < 0) return '';
    var name = lines[index].split(_method).last;
    if (name.trim().replaceAll(':', '').isEmpty) {
      name = lines.elementAtOrNull(index + 1) ?? '';
    }
    final tail = RegExp(r'(?<!\d)(\d{4})(?!\d)').firstMatch(name)?[1];
    final available = book.usable.where(PaymentReceipt.usable);
    final matches = available.where((a) {
      if (tail != null && a.tail != tail) return false;
      return a.name.isNotEmpty && name.contains(a.name) ||
          a.bank?.isNotEmpty == true && name.contains(a.bank!);
    }).toList();
    return matches.length == 1 ? matches.single.id : '';
  }

  ReceiptScan? read(List<String> lines) {
    final text = lines.join('\n');
    if (_unsafe.hasMatch(text)) return null;
    var verifySettlement = false;
    if (_currency.hasMatch(text)) {
      if (!RegExp('人民币|CNY').hasMatch(text)) return null;
      final foreign = lines.where(_currency.hasMatch);
      if (foreign.any((s) => !_deduction.hasMatch(s))) {
        // A foreign original price may lose its label on a low-res image.
        // Only offer the isolated signed header with separate FX evidence.
        // Never treat the foreign price as the settlement or auto-select it.
        final signed = lines.where(
          (s) => RegExp(r'^[+-]¥?\d{1,9}\.\d{2}$').hasMatch(s),
        );
        if (!text.contains('汇率') ||
            signed.length != 1 ||
            !_payment.hasMatch(text) ||
            lines.indexOf(signed.single) >= lines.indexOf(foreign.first)) {
          return null;
        }
        verifySettlement = true;
      }
    }
    final paid = _payment.hasMatch(text);
    final credit = _credit.hasMatch(text);
    final transfer = _transfer.hasMatch(text);
    final label = _label.hasMatch(text);
    final date = _when(lines);
    final journal = ledger || _signPrice.hasMatch(text) && date.day != null;
    if (!paid && !credit && !label && !_context.hasMatch(text) && !journal) {
      return null;
    }
    final amounts = _amounts(lines).toList();
    if (amounts.isEmpty && !(label || paid || credit)) return null;
    final best = amounts.fold(0, (int r, m) => math.max(r, m.rank));
    final exact = amounts.where((m) => m.rank == best);
    final values = exact.map((m) => m.value).toSet();
    final sign = exact.firstOrNull?.sign;
    final outgoing = paid || label && !credit;
    final positive = sign == '+' || sign != '-' && credit;
    final mixed = exact.map((m) => m.sign).toSet().length > 1;
    final uncertain =
        transfer ||
        mixed ||
        positive && outgoing ||
        !positive && credit ||
        !outgoing && !credit && (sign == null || sign.isEmpty);
    final name = _name(lines, exact.firstOrNull?.line ?? -1);
    final amount = values.length == 1 ? values.first : 0;
    final draft = IntakeDraft(
      amount: amount,
      day: date.day ?? 0,
      clock: date.clock,
      income: positive,
      account: _account(lines),
      title: name,
      category: IntakeDraft.categoryHint(book, name, income: positive),
      candidates: amount == 0 ? values.take(6).toList() : const [],
    );
    return ReceiptScan._(
      draft,
      hasDate: date.day != null,
      inferredYear: date.inferred,
      uncertainFlow: uncertain,
      warning: verifySettlement
          ? '核对人民币实付'
          : transfer
          ? '转账，核对类型'
          : uncertain
          ? '核对收支方向'
          : date.invalid
          ? '核对日期'
          : mixed || amount == 0
          ? '核对金额'
          : null,
    );
  }
}
