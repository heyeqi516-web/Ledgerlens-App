part of 'book.dart';

// Synthetic, editable household example. The dates and amounts are fixtures;
// there is no second set of totals for the views. A transaction is posted by
// the same ledger methods used by a personal book.
LedgerBook buildShowcase({bool extended = false}) =>
    _Showcase().build(extended: extended);

typedef _TicketSlot = ({int date, String time, int raw, String account});

class _Showcase {
  final b = LedgerBook.blank(demo: true);
  static const bank = '招商银行',
      credit = '工行信用卡',
      ali = '支付宝',
      wechat = '微信',
      plasma = 'Plasma 卡',
      usa = '美国区',
      turkey = '土耳其区';
  static const _prices = {
    'USD': 6675000,
    'EUR': 7720000,
    'GBP': 8860000,
    'HKD': 858000,
    'TWD': 202000,
    'JPY': 44500,
    'KRW': 5100,
    'MYR': 1605000,
    'CAD': 4690000,
    'TRY': 130930,
    'USDT': 6670000,
    'USDC': 6670000,
    'BTC': 295000000000,
    'ETH': 9300000000,
    'SOL': 394000000,
    'BNB': 2940000000,
  };

  static const _closing = {
    bank: 2348620,
    credit: -192600,
    ali: 184260,
    wechat: 32680,
    plasma: 6905,
    turkey: 1500,
  };
  int day(int month, int date) => dayOffset(DateTime(2026, month, date));

  LedgerBook build({required bool extended}) {
    b.budget = 1200000;
    b.options.addAll({
      'recent': ali,
      'postDue': true,
      'autoFrom': '2026-07-01',
    });
    for (final r in _prices.entries) {
      b.rates[r.key] = Quote(r.value, '2026-12-01', '示例');
    }
    for (final e in const {
      'coffee': '咖啡饮品',
      'home': '居住',
      'phone': '通讯',
      'interest': '理财',
      'cash': '红包',
    }.entries) {
      b.category(e.key)!.name = e.value;
    }
    b.categories.add(Category('otherIncome', '其他', Kind.pay, income: true));
    b.accounts.addAll([
      Account(bank, bank, 0, type: AccountType.bank, tail: '3321'),
      Account(
        credit,
        credit,
        0,
        type: AccountType.credit,
        tail: '8806',
        style: 3,
        icon: 3,
        limit: 2000000,
        dueDay: 18,
      ),
      Account(ali, ali, 0, style: 2, icon: 5),
      Account(wechat, wechat, 0, style: 1, icon: 1),
      Account(
        plasma,
        plasma,
        0,
        type: AccountType.virtual,
        unit: 'USD',
        tail: '0427',
        style: 4,
        icon: 11,
      ),
      Account(
        usa,
        usa,
        0,
        type: AccountType.store,
        unit: 'USD',
        track: false,
        included: false,
        style: 6,
        icon: 8,
      ),
      Account(
        turkey,
        turkey,
        0,
        type: AccountType.store,
        unit: 'TRY',
        style: 6,
        icon: 8,
      ),
      Account(
        'huabei',
        '花呗',
        -246000,
        type: AccountType.installment,
        principal: 246000,
        origin: '2026-10-03',
        note: '换手机，分 3 期',
        style: 2,
        icon: 5,
      ),
      Account(
        'vehicle',
        '车贷',
        -1800000,
        type: AccountType.installment,
        principal: 1800000,
        origin: '2026-06-20',
        style: 1,
      ),
      Account(
        'friend',
        '小林',
        -300000,
        type: AccountType.debt,
        principal: 300000,
        origin: '2026-08-01',
        style: 5,
        icon: 7,
      ),
    ]);
    _templates();
    _subscriptions();
    _incomeAndTransfers();
    _december();
    _history();
    _payCardStatements();
    if (extended) {
      // Only the original journal links to scheduled bills and liabilities.
      // Clock changes must not re-date these payments or create future ones.
      if (today.isBefore(sampleDay)) {
        for (final e in b.records.values.where((e) => e.day > 0).toList()) {
          b.remove(e);
        }
      }
      b._addSampleMonths(fresh: true);
    }
    final changes = b.computeChanges();
    // Opening balances precede the linked journal. They are genuine
    // opening balances, so editing income or deleting a debit changes net assets.
    for (final e in _closing.entries) {
      b.card(e.key)!.opening = e.value - (changes[e.key] ?? 0);
    }
    b.touch();
    final from = b.card(bank)!;
    b.arrange(b.card('huabei')!, b.card(ali)!, start: day(13, 10), periods: 2);
    b.arrange(b.card('vehicle')!, from, start: day(13, 20), periods: 7);
    b.arrange(b.card('friend')!, from, start: day(15, 1), periods: 1);
    for (final e in b.records.values) {
      if (e.counts && e.categoryId.isNotEmpty) {
        if (e.id.startsWith('sample-') && b.merchants.containsKey(e.title)) {
          continue;
        }
        b.merchants[e.title] = e.categoryId;
      }
    }
    // A second dated snapshot values the wallet and future payments only.
    // Previously posted amounts keep their original rates.
    const marks = {
      'USD': 6691604,
      'EUR': 7142500,
      'GBP': 8544233,
      'HKD': 853791,
      'TWD': 202200,
      'JPY': 41154,
      'KRW': 5008,
      'MYR': 1609800,
      'CAD': 4662679,
      'TRY': 129600,
      'USDT': 6685809,
      'USDC': 6689429,
      'BTC': 328905721991,
      'ETH': 10576816269,
      'SOL': 402633815,
      'BNB': 3102562215,
    };
    for (final item in marks.entries) {
      b.rates[item.key] = Quote(item.value, '2026-12-29', '示例');
    }
    b.touch();
    return b;
  }

  void _templates() {
    for (final (name, amount, category, source) in const [
      ('咖啡', 1590, 'coffee', wechat),
      ('矿泉水', 200, 'coffee', ali),
      ('早餐', 800, 'food', wechat),
      ('零食', 1200, 'daily', credit),
    ]) {
      b.templates.add(
        QuickItem(
          Entry(
            day(12, 29),
            '08:00',
            name,
            amount,
            b.category(category)!.icon,
            id: b.newId('t'),
            account: source,
            categoryId: category,
          ),
        ),
      );
    }
  }

  void _subscriptions() {
    // A plan can predate the journal. Preserve its billing day, but never
    // turn an earlier cycle into a new debit or an unconfirmed liability.
    void subscription(
      int month,
      int date,
      String title,
      int raw,
      String source,
      String category, {
      Repeat future = Repeat.yearly,
      String? anchor,
      String group = '',
    }) {
      final unit = b.card(source)!.unit;
      final annual = month > 12;
      final cat = b.category(category)!;
      final p = b.add(
        Entry(
          anchor == null ? day(month, date) : parseDate(anchor)!,
          '07:00',
          title,
          b.convert(raw, unit)!,
          cat.icon,
          unit: unit,
          nativeAmount: raw,
          flow: Flow.planned,
          account: source,
          categoryId: category,
          subtype: group,
          repeat: annual ? future : Repeat.monthly,
          auto: true,
          remind: true,
          reminderLead: 1,
        ),
      );
      if (!annual) {
        final earlier = p.occurrenceCount(day(month, date) - 1);
        for (int i = 0; i < earlier; i++) {
          b.pausedAuto.add(p.copy(day: p.occurrenceDay(i)).occurrenceKey);
        }
        for (int m = month; m <= 12; m++) {
          final when = day(m, date);
          b.confirm(
            p.copy(day: when),
            actualDay: when,
            time: p.time,
          );
        }
      }
    }

    for (final (anchor, name, amount, source, category, group) in const [
      ('2025-10-01', '中国移动话费', 5800, ali, 'phone', '通讯'),
      ('2025-04-01', '中国电信宽带', 10200, bank, 'phone', '通讯'),
      ('2026-05-04', 'X 订阅', 1940, turkey, 'cloud', '社交'),
      ('2025-08-06', 'YouTube Premium', 1399, usa, 'music', '视频'),
      ('2026-06-10', 'Claude Max 5x', 12499, plasma, 'cloud', 'AI 工具'),
      ('2026-03-20', 'Telegram Premium', 499, usa, 'cloud', '社交'),
      ('2026-08-23', 'Google AI Pro', 1999, usa, 'cloud', 'AI 工具'),
      ('2026-09-24', 'Firecrawl Hobby', 1600, plasma, 'cloud', '开发'),
      ('2025-12-25', 'Workers Paid', 500, plasma, 'cloud', '开发'),
      ('2024-12-26', 'iCloud+ 2TB', 6800, bank, 'cloud', '云与存储'),
      ('2026-01-28', 'Spotify Premium', 1199, usa, 'music', '音乐'),
      ('2026-07-28', 'ChatGPT Plus', 1999, usa, 'cloud', 'AI 工具'),
      ('2026-04-29', 'Copilot Pro', 1000, plasma, 'cloud', '开发'),
    ]) {
      final first = DateTime.parse(anchor);
      subscription(
        first.year < 2026 ? 7 : math.max(7, first.month),
        first.day,
        name,
        amount,
        source,
        category,
        anchor: anchor,
        group: group,
      );
    }

    // Two direct purchases followed by a three-month pass. The ended
    // subscription leaves its posted receipts but no upcoming payment.
    final pass = Entry(
      day(9, 15),
      '07:30',
      '影音月卡',
      b.convert(1799, 'USD')!,
      Kind.music,
      account: usa,
      unit: 'USD',
      nativeAmount: 1799,
      categoryId: 'music',
    );
    for (final m in [7, 8]) {
      b.add(pass.copy(day: day(m, 15)));
    }
    final ended = b.add(
      pass.copy(flow: Flow.planned, repeat: Repeat.monthly, limit: 3),
    );
    for (final when in b.occurrences(ended, day(9, 1), day(11, 30)).toList()) {
      b.confirm(when, actualDay: when.day, time: when.time);
    }
    b.remove(ended);

    for (final (month, date, name, amount, source) in const [
      (13, 12, '1Password 个人', 3588, plasma),
      (15, 3, 'Raycast Pro 年付', 9600, plasma),
      (20, 8, '黑胶 VIP 年付', 15800, ali),
      (18, 18, 'Super 年付', 8499, usa),
    ]) {
      subscription(
        month,
        date,
        name,
        amount,
        source,
        name.contains('黑胶') ? 'music' : 'cloud',
      );
    }
    subscription(14, 15, '大会员季卡', 6800, ali, 'music', future: Repeat.quarterly);
  }

  Entry _row(
    int month,
    int date,
    String time,
    String title,
    String category,
    int fen,
    String source, [
    String detail = '',
  ]) {
    final c = b.category(category)!;
    return Entry(
      day(month, date),
      time,
      title,
      fen,
      c.icon,
      flow: c.income ? Flow.income : Flow.expense,
      categoryId: category,
      account: source,
      subtype: detail,
    );
  }

  void _incomeAndTransfers() {
    for (int m = 7; m <= 12; m++) {
      final idx = m - 7;
      // Older unassigned income counts toward the report but was not
      // paid into any of the accounts that track balances.
      b.add(
        _row(
          m,
          5,
          '09:16',
          '工资',
          'pay',
          1860000,
          m == 8 || m == 10 ? '' : bank,
        ),
      );
      b.add(
        _row(
          m,
          28,
          '11:39',
          '理财收益',
          'interest',
          const [2540, 3340, 2380, 2890, 2620, 2520][idx],
          ali,
        ),
      );
      if (m != 9) {
        b.add(
          _row(
            m,
            const [18, 17, 0, 22, 12, 12][idx],
            '11:47',
            '退货退款',
            'refund',
            const [15920, 6440, 0, 5510, 6520, 7330][idx],
            ali,
          ),
        );
      }
      switch (m) {
        case 7:
          b.add(_row(m, 18, '15:25', '设计稿费', 'freelance', 208990, ali));
          b.add(_row(m, 16, '12:05', '插画稿费', 'freelance', 11030, ali));
        case 8:
          b.add(_row(m, 18, '11:30', '设计稿费', 'freelance', 151720, ali));
          b.add(_row(m, 17, '08:18', '收到红包', 'cash', 1880, wechat));
          b.add(_row(m, 27, '19:46', '收到红包', 'cash', 8800, wechat));
        case 9:
          b.add(_row(m, 25, '10:30', '项目奖金', 'bonus', 600000, ''));
        case 10:
          b.add(_row(m, 31, '09:18', '收到红包', 'cash', 888, wechat));
        case 12:
          b.add(_row(m, 25, '15:30', '年终奖', 'bonus', 500000, bank));
          b.add(_row(m, 14, '14:08', '收到红包', 'cash', 1880, wechat));
      }
      if (m == 9 || m == 10) {
        b.add(
          _row(
            m,
            m == 9 ? 6 : 3,
            '16:25',
            '周末出游',
            'trip',
            m == 9 ? 54200 : 47470,
            bank,
          ),
        );
      }
      b.add(_row(m, 8, '09:30', '房租', 'home', 420000, bank));
      b.add(
        _row(
          m,
          15,
          '17:10',
          '水电燃气',
          'home',
          const [18220, 17650, 21330, 20100, 24090, 16490][idx],
          ali,
        ),
      );
      void move(int date, String time, String to, int amount) {
        b.transfer(
          bank,
          to,
          amount,
          day: day(m, date),
          time: time,
          title: '$bank → $to',
          received: to == plasma ? 13480 : null,
        );
      }

      move(5, '12:15', wechat, 100000);
      move(5, '12:20', ali, 300000);
      move(9, '11:20', plasma, 90000);
      if (m >= 9 && m <= 11) {
        b.transfer(
          ali,
          bank,
          43300,
          day: day(m, 8),
          time: '16:20',
          title: '零钱转存',
        );
      }
      void pay(String id, int date, int value) {
        final card = b.card(id)!;
        b.add(
          Entry(
            day(m, date),
            id == 'huabei' ? '10:05' : '09:00',
            '还款 · ${card.name}',
            value,
            Kind.train,
            flow: Flow.transfer,
            account: switch (id) {
              'huabei' => ali,
              'friend' => wechat,
              _ => bank,
            },
            to: id,
            intoAmount: value,
            link: 'settle:$id',
          ),
        );
      }

      if (m <= 11) pay('vehicle', 20, 150000);
      if (m == 11) pay('huabei', 10, 82000);
      if (m == 11) pay('friend', 28, 100000);
    }
  }

  void _payCardStatements() {
    final statements = <int, int>{};
    for (final e in b.records.values) {
      if (e.account != credit || e.flow != Flow.expense) continue;
      final month = dateAt(e.day).month;
      statements[month] = (statements[month] ?? 0) + e.raw;
    }
    for (int m = 8; m <= 12; m++) {
      b.transfer(
        bank,
        credit,
        statements[m - 1]!,
        day: day(m, 18),
        time: '09:30',
        title: '信用卡还款',
      );
    }
  }

  // A month of individually authored payments. Grouping and category
  // drill-downs use these actual rows, including the foreign subscriptions.
  void _december() {
    for (final (d, time, name, category, amount, source, detail) in const [
      (1, '07:48', '早餐', 'food', 1190, wechat, ''),
      (1, '08:20', '滴滴出行', 'train', 2200, ali, ''),
      (1, '12:23', '饿了么', 'food', 4241, ali, '外卖'),
      (1, '19:12', '电影票', 'music', 3000, ali, ''),
      (1, '21:17', '盒马', 'daily', 5889, ali, ''),
      (2, '07:50', '早餐', 'food', 1120, wechat, ''),
      (2, '12:26', '美团', 'food', 3873, ali, '外卖'),
      (2, '14:48', '滴滴出行', 'train', 1820, ali, ''),
      (2, '18:28', '地铁', 'train', 600, ali, ''),
      (2, '19:34', '淘宝', 'market', 2367, ali, '生活用品'),
      (3, '07:42', '早餐', 'food', 750, ali, ''),
      (3, '08:11', '地铁', 'train', 500, ali, ''),
      (3, '09:23', '牛肉面', 'food', 1340, wechat, ''),
      (3, '12:28', '美团', 'food', 1993, ali, '外卖'),
      (3, '19:38', '晚餐', 'food', 4577, wechat, ''),
      (4, '07:46', '早餐', 'food', 650, ali, ''),
      (4, '08:09', '地铁', 'train', 500, ali, ''),
      (4, '18:22', '地铁', 'train', 600, ali, ''),
      (4, '18:52', '羽毛球馆', 'fitness', 4590, wechat, ''),
      (4, '19:31', '滴滴出行', 'train', 1040, wechat, ''),
      (5, '12:37', '饿了么', 'food', 3395, ali, '外卖'),
      (5, '19:36', '晚餐', 'food', 6515, ali, ''),
      (6, '09:47', '早餐', 'food', 1686, ali, ''),
      (6, '12:46', '美团', 'food', 3190, ali, '外卖'),
      (6, '17:50', '永辉超市', 'daily', 16338, ali, ''),
      (6, '18:53', '山姆会员商店', 'daily', 39643, credit, ''),
      (6, '19:10', '自助餐', 'food', 24580, credit, '和朋友'),
      (6, '21:43', '淘宝', 'market', 13063, ali, '生活用品'),
      (7, '07:34', '早餐', 'food', 700, ali, ''),
      (7, '08:27', '地铁', 'train', 300, ali, ''),
      (7, '09:45', '瑞幸咖啡', 'coffee', 2837, wechat, ''),
      (7, '12:13', '饿了么', 'food', 2033, ali, '外卖'),
      (7, '18:55', '地铁', 'train', 400, ali, ''),
      (7, '19:05', '牛肉面', 'food', 2330, wechat, ''),
      (8, '07:36', '早餐', 'food', 920, wechat, ''),
      (8, '08:14', 'Manner', 'coffee', 2403, ali, ''),
      (8, '12:43', '美团', 'food', 2970, ali, '外卖'),
      (8, '18:55', '滴滴出行', 'train', 4580, ali, ''),
      (8, '19:16', '晚餐', 'food', 3727, wechat, ''),
      (8, '19:19', '桌游', 'music', 3000, ali, ''),
      (9, '07:34', '早餐', 'food', 740, ali, ''),
      (9, '08:28', '地铁', 'train', 600, ali, ''),
      (9, '12:38', '饿了么', 'food', 3519, ali, '外卖'),
      (9, '14:19', '瑞幸咖啡', 'coffee', 1340, wechat, ''),
      (9, '18:22', '地铁', 'train', 600, ali, ''),
      (9, '19:18', '牛肉面', 'food', 7041, wechat, '两人份'),
      (10, '07:53', '早餐', 'food', 680, ali, ''),
      (10, '08:24', '地铁', 'train', 400, ali, ''),
      (10, '12:20', '美团', 'food', 4164, ali, '外卖'),
      (10, '19:29', '晚餐', 'food', 2876, ali, ''),
      (11, '07:41', '早餐', 'food', 880, wechat, ''),
      (11, '08:12', '地铁', 'train', 300, ali, ''),
      (11, '09:30', '星巴克', 'coffee', 1100, wechat, ''),
      (11, '12:37', '饿了么', 'food', 3680, ali, '外卖'),
      (11, '19:24', '晚餐', 'food', 7600, ali, ''),
      (11, '22:34', '京东', 'market', 10560, ali, '个护'),
      (12, '12:43', '饿了么', 'food', 2507, ali, '外卖'),
      (12, '19:32', '淘宝', 'market', 12720, ali, '生活用品'),
      (12, '21:40', '水果', 'daily', 1723, ali, ''),
      (13, '12:18', '美团', 'food', 3130, ali, '外卖'),
      (13, '18:49', '山姆会员商店', 'daily', 41627, credit, ''),
      (13, '19:17', '海底捞', 'food', 17953, wechat, '和朋友'),
      (13, '21:28', '盒马', 'daily', 2500, ali, ''),
      (14, '07:50', '早餐', 'food', 930, wechat, ''),
      (14, '08:28', '地铁', 'train', 300, ali, ''),
      (14, '14:25', '瑞幸咖啡', 'coffee', 970, ali, ''),
      (14, '17:51', '地铁', 'train', 300, ali, ''),
      (14, '19:53', '海底捞', 'food', 6160, wechat, '和朋友'),
      (14, '21:38', '淘宝', 'market', 86750, credit, '生活用品'),
      (15, '07:32', '早餐', 'food', 1770, wechat, ''),
      (15, '08:28', '地铁', 'train', 300, ali, ''),
      (15, '12:34', '饿了么', 'food', 2660, ali, '外卖'),
      (15, '14:22', 'Manner', 'coffee', 3890, wechat, ''),
      (15, '17:52', '地铁', 'train', 700, ali, ''),
      (15, '19:36', '永辉超市', 'daily', 14850, ali, ''),
      (15, '21:13', '京东', 'learning', 7200, ali, '教材'),
      (15, '22:22', '京东', 'market', 8590, ali, '个护'),
      (16, '07:42', '早餐', 'food', 1040, wechat, ''),
      (16, '09:47', '瑞幸咖啡', 'coffee', 1590, ali, ''),
      (16, '18:17', '地铁', 'train', 500, ali, ''),
      (16, '18:26', '地铁', 'train', 400, ali, ''),
      (16, '19:10', '麦当劳', 'food', 3230, wechat, ''),
      (17, '07:44', '早餐', 'food', 810, ali, ''),
      (17, '08:31', '地铁', 'train', 500, ali, ''),
      (17, '12:16', '饿了么', 'food', 3083, ali, '外卖'),
      (17, '15:13', '麦当劳', 'food', 3600, wechat, ''),
      (17, '18:20', '地铁', 'train', 600, ali, ''),
      (17, '19:38', '沙县小吃', 'food', 3547, ali, ''),
      (18, '07:32', '早餐', 'food', 1100, wechat, ''),
      (18, '08:24', '地铁', 'train', 300, ali, ''),
      (18, '12:42', '美团', 'food', 5190, ali, '外卖'),
      (18, '18:27', '地铁', 'train', 300, ali, ''),
      (18, '19:18', '晚餐', 'food', 8760, wechat, ''),
      (18, '19:52', '蔬菜', 'daily', 1290, wechat, ''),
      (19, '12:39', '星巴克', 'coffee', 2730, wechat, ''),
      (20, '12:33', '麦当劳', 'food', 13440, wechat, '和朋友'),
      (20, '18:06', '饿了么', 'food', 5550, ali, '外卖'),
      (20, '22:27', '京东', 'market', 34200, ali, '运动装备'),
      (21, '07:34', '早餐', 'food', 1040, wechat, ''),
      (21, '14:47', '瑞幸咖啡', 'coffee', 1180, wechat, ''),
      (21, '19:11', '晚餐', 'food', 7210, wechat, ''),
      (22, '07:29', '早餐', 'food', 820, wechat, ''),
      (22, '08:29', '地铁', 'train', 500, ali, ''),
      (22, '12:28', '美团', 'food', 3903, ali, '外卖'),
      (22, '18:34', '地铁', 'train', 600, ali, ''),
      (22, '19:08', '海底捞', 'food', 14217, wechat, '和朋友'),
      (22, '19:54', '牛肉面', 'food', 3000, wechat, ''),
      (23, '07:34', '早餐', 'food', 690, ali, ''),
      (23, '08:35', '地铁', 'train', 600, ali, ''),
      (23, '18:21', '地铁', 'train', 500, ali, ''),
      (23, '19:30', '沙县小吃', 'food', 4709, wechat, ''),
      (23, '21:38', '音乐会', 'music', 15499, ali, ''),
      (23, '22:45', '沙县小吃', 'food', 2152, ali, ''),
      (24, '08:26', '地铁', 'train', 500, ali, ''),
      (24, '12:29', '美团', 'food', 3750, ali, '外卖'),
      (24, '13:43', '晚餐', 'food', 5311, ali, ''),
      (24, '14:31', '星巴克', 'coffee', 2000, ali, ''),
      (24, '18:18', '地铁', 'train', 500, ali, ''),
      (24, '19:18', '烤肉', 'food', 12809, wechat, '和朋友'),
      (25, '07:53', '早餐', 'food', 1190, wechat, ''),
      (25, '08:22', '地铁', 'train', 300, ali, ''),
      (25, '17:17', '瑞幸咖啡', 'coffee', 790, ali, ''),
      (25, '18:18', '地铁', 'train', 400, ali, ''),
      (25, '19:12', '烤肉', 'food', 5830, wechat, '和朋友'),
      (25, '21:55', '京东', 'market', 30600, ali, '生活用品'),
      (26, '07:56', '早餐', 'food', 830, wechat, ''),
      (26, '19:11', '晚餐', 'food', 6469, wechat, ''),
      (26, '19:55', '水果', 'daily', 4330, ali, ''),
      (26, '21:35', '电影票', 'music', 5641, ali, ''),
      (27, '07:45', '早餐', 'food', 1200, wechat, ''),
      (27, '17:22', '滴滴出行', 'train', 1490, ali, ''),
      (27, '19:36', '晚餐', 'food', 5620, wechat, ''),
      (28, '07:39', '瑞幸咖啡', 'coffee', 990, wechat, ''),
      (28, '08:26', '地铁', 'train', 400, ali, ''),
      (28, '12:11', '午餐', 'food', 3291, wechat, ''),
      (28, '18:49', '地铁', 'train', 500, ali, ''),
      (28, '19:43', '饿了么', 'food', 4449, ali, '外卖'),
      (28, '21:05', '淘宝', 'market', 8060, ali, '零食'),
      (29, '07:50', '早餐', 'food', 710, wechat, ''),
      (29, '08:21', '地铁', 'train', 500, ali, ''),
    ]) {
      b.add(_row(12, d, time, name, category, amount, source, detail));
    }
  }

  void _history() {
    // The smaller months are derived deterministically from an everyday
    // routine plus a few trips, shopping days and coffee stops.
    for (final (m, d, time) in const [
      (7, 9, '09:03'),
      (7, 18, '11:50'),
      (7, 24, '14:33'),
      (8, 5, '10:12'),
      (8, 27, '14:32'),
      (9, 6, '14:33'),
      (9, 15, '09:09'),
      (9, 24, '14:00'),
      (10, 12, '09:53'),
      (11, 10, '14:22'),
      (11, 12, '07:47'),
      (11, 23, '14:35'),
      (11, 26, '14:43'),
      (11, 30, '14:54'),
    ]) {
      final breakfast = m == 11 && d == 12;
      b.add(
        _row(
          m,
          d,
          time,
          breakfast ? '早餐' : '瑞幸咖啡',
          breakfast ? 'food' : 'coffee',
          1590,
          wechat,
        ),
      );
    }
    for (final (time, name, category, value, source, detail) in const [
      ('10:48', '盒马', 'daily', 8160, ali, '买菜'),
      ('11:51', '饿了么', 'food', 3700, ali, '外卖'),
      ('18:45', '海底捞', 'food', 19230, credit, '和朋友'),
      ('21:27', '水果', 'daily', 2420, wechat, ''),
      ('21:58', '京东', 'market', 2430, ali, '护肤品'),
    ]) {
      b.add(_row(10, 24, time, name, category, value, source, detail));
    }
    b.add(_row(11, 4, '16:38', '京东', 'market', 6650, ali));
    // The first week in December also contains this Monday. Keep its
    // commuting and meals separate from the November shopping routine.
    for (final (time, name, category, amount, source) in const [
      ('07:39', '早餐', 'food', 1220, wechat),
      ('08:16', '地铁', 'train', 400, ali),
      ('12:07', '午餐', 'food', 3190, ali),
      ('17:32', '地铁', 'train', 600, ali),
      ('18:13', '晚餐', 'food', 3980, ali),
      ('21:49', '滴滴出行', 'train', 5270, wechat),
    ]) {
      b.add(_row(11, 30, time, name, category, amount, source));
    }
    for (final (d, v) in const [(4, 9200), (13, 11620), (26, 19000)]) {
      b.add(_row(11, d, '21:07', d == 13 ? '京东' : '淘宝', 'market', v, ali));
    }
    // A few larger purchases go on the credit card. Each following
    // statement is paid from the bank in full on the 18th.
    for (final (m, d, name, cat, amount) in const [
      (7, 19, '露营用品', 'market', 38100),
      (7, 11, '周末采购', 'daily', 26900),
      (7, 10, '朋友聚餐', 'food', 20600),
      (8, 8, '家用电器', 'market', 56800),
      (8, 16, '家庭聚餐', 'food', 27100),
      (8, 23, '演出门票', 'music', 29500),
      (8, 27, '周末短途', 'trip', 77700),
      (8, 30, '京东', 'market', 58200),
      (8, 1, '山姆会员商店', 'daily', 20420),
      (9, 19, '运动装备', 'market', 54200),
      (9, 16, '朋友聚餐', 'food', 26100),
      (9, 27, '山姆会员商店', 'daily', 33800),
      (9, 30, '演出门票', 'music', 21790),
      (10, 15, '数码配件', 'market', 87200),
      (10, 14, '周末采购', 'daily', 45220),
      (11, 22, '周末短途', 'trip', 69150),
      (11, 28, '山姆会员商店', 'daily', 62400),
      (11, 14, '盒马', 'daily', 14650),
      (11, 21, '生日礼物', 'gift', 20000),
      (11, 7, '周末采购', 'daily', 28900),
    ]) {
      b.add(_row(m, d, '18:49', name, cat, amount, credit));
    }

    // Only daily CNY counts and budgets, including the authored expenses
    // above. Merchant names, clocks and individual amounts are generated.
    const days = <List<(int, int)>>[
      // 7 月
      [
        (8, 25910),
        (7, 18650),
        (5, 10010),
        (3, 8280),
        (6, 24340),
        (7, 15340),
        (6, 21580),
        (5, 431270),
        (7, 19610),
        (7, 36590),
        (4, 42090),
        (2, 18300),
        (7, 22000),
        (5, 8280),
        (7, 27390),
        (4, 15880),
        (6, 10750),
        (5, 26130),
        (3, 58700),
        (7, 17900),
        (5, 6870),
        (5, 8710),
        (6, 10350),
        (5, 11190),
        (4, 15430),
        (4, 28430),
        (5, 14410),
        (5, 11260),
        (6, 14580),
        (5, 9610),
        (5, 10710),
      ],
      // 8 月
      [
        (7, 67660),
        (3, 8190),
        (4, 18320),
        (4, 6030),
        (7, 20760),
        (6, 12880),
        (4, 17400),
        (6, 538100),
        (5, 27300),
        (5, 16830),
        (6, 13820),
        (6, 20640),
        (6, 13560),
        (5, 14390),
        (7, 47230),
        (5, 53160),
        (3, 4360),
        (6, 13360),
        (2, 5120),
        (4, 14650),
        (6, 22290),
        (1, 28290),
        (5, 59790),
        (5, 19080),
        (3, 1900),
        (9, 31120),
        (8, 98200),
        (4, 40110),
        (5, 27700),
        (2, 65390),
        (5, 21210),
      ],
      // 9 月
      [
        (8, 31540),
        (3, 5030),
        (6, 14270),
        (6, 11090),
        (3, 18860),
        (5, 71470),
        (4, 14400),
        (7, 436460),
        (6, 31100),
        (4, 8370),
        (4, 10270),
        (5, 25880),
        (5, 24200),
        (4, 30640),
        (6, 30060),
        (7, 47070),
        (6, 11330),
        (5, 11530),
        (4, 73940),
        (4, 29730),
        (8, 41970),
        (3, 33160),
        (4, 8340),
        (6, 24600),
        (5, 27820),
        (2, 20500),
        (3, 56060),
        (6, 30520),
        (7, 24770),
        (8, 49030),
      ],
      // 10 月
      [
        (9, 35380),
        (6, 21490),
        (3, 57360),
        (3, 11760),
        (4, 4630),
        (7, 38830),
        (6, 18630),
        (7, 441520),
        (7, 24500),
        (4, 30320),
        (3, 7370),
        (5, 10680),
        (5, 21540),
        (7, 60500),
        (9, 129350),
        (4, 28430),
        (4, 21140),
        (3, 30180),
        (5, 12400),
        (6, 13380),
        (6, 14670),
        (5, 25760),
        (5, 5450),
        (5, 35940),
        (4, 13150),
        (7, 18080),
        (4, 9430),
        (5, 18240),
        (6, 10650),
        (4, 8140),
        (3, 9530),
      ],
      // 11 月
      [
        (5, 42790),
        (2, 800),
        (4, 6870),
        (7, 29650),
        (6, 15580),
        (5, 11120),
        (4, 39950),
        (3, 431310),
        (4, 4700),
        (5, 12860),
        (5, 14840),
        (5, 17900),
        (7, 24120),
        (5, 62140),
        (5, 43190),
        (6, 13700),
        (6, 33960),
        (7, 14150),
        (5, 10980),
        (6, 16790),
        (5, 39720),
        (6, 88300),
        (7, 34750),
        (5, 9880),
        (7, 13050),
        (10, 36520),
        (4, 4720),
        (3, 74440),
        (4, 8780),
        (7, 16250),
      ],
    ];
    const mobile = [
      (52, 136260),
      (38, 123010),
      (42, 205410),
      (41, 173200),
      (46, 193920),
    ];
    for (int i = 0; i < days.length; i++) {
      _everyday(i + 7, days[i], mobile[i]);
    }
  }

  void _everyday(int month, List<(int, int)> days, (int, int) mobile) {
    final counts = [for (final d in days) d.$1];
    final amounts = [for (final d in days) d.$2];
    var (walletCount, walletTotal) = mobile;
    for (final e in b.records.values) {
      if (e.flow != Flow.expense || e.unit != 'CNY') continue;
      final date = dateAt(e.day);
      if (date.month != month) continue;
      counts[date.day - 1]--;
      amounts[date.day - 1] -= e.raw;
      if (e.account == wechat) {
        walletCount--;
        walletTotal -= e.raw;
      }
    }

    // Reserve a commute or errand on the primary wallet on each active
    // day. Distribute the remaining slots and cents by cumulative weights
    // so every monthly and daily budget closes without adjustment entries.
    List<int> divide(int total, List<int> weights) {
      final sum = weights.reduce((a, b) => a + b);
      int prior = 0, cumulative = 0;
      final parts = <int>[];
      for (final weight in weights) {
        cumulative += weight;
        final through = cumulative * total ~/ sum;
        parts.add(through - prior);
        prior = through;
      }
      return parts;
    }

    final wallet = divide(walletCount, [
      for (final n in counts) math.max(0, n - 1),
    ]);
    const minimum = 250;
    final shares = divide(walletTotal - minimum * walletCount, [
      for (int i = 0; i < days.length; i++)
        if (wallet[i] > 0) amounts[i] - minimum * counts[i] else 0,
    ]);
    final generated = <_TicketSlot>[];
    for (int i = 0; i < days.length; i++) {
      final other = wallet[i], primary = counts[i] - other;
      final reserve = shares[i] + minimum * other;
      generated.addAll(
        _routine(month, i + 1, primary, amounts[i] - reserve, ali),
      );
      generated.addAll(_routine(month, i + 1, other, reserve, wechat));
    }
    _categorise(month, generated);
  }

  // Historical shopping mix, in counts and CNY cents. First choose a
  // plausible price for each category. Meals use the remaining slots.
  void _categorise(int month, List<_TicketSlot> generated) {
    const mix = {
      'gift': [(1, 6600), (0, 0), (0, 0), (2, 26600), (1, 20000)],
      'fitness': [(2, 9530), (1, 4580), (0, 0), (1, 7750), (0, 0)],
      'learning': [(0, 0), (1, 6490), (0, 0), (1, 8200), (0, 0)],
      'doctor': [(0, 0), (0, 0), (0, 0), (0, 0), (3, 20520)],
      'music': [(0, 0), (6, 68850), (3, 36890), (1, 3000), (2, 15590)],
      'daily': [
        (16, 121560),
        (16, 202900),
        (13, 182190),
        (8, 94750),
        (18, 175080),
      ],
      'market': [
        (6, 60190),
        (12, 198210),
        (9, 124040),
        (10, 204760),
        (4, 46470),
      ],
      'coffee': [
        (14, 24510),
        (16, 34830),
        (11, 23130),
        (13, 27740),
        (16, 30700),
      ],
      'train': [
        (47, 42980),
        (37, 40540),
        (46, 32050),
        (50, 42430),
        (48, 54290),
      ],
    };
    final targets = mix.map((key, values) => MapEntry(key, values[month - 7]));
    final free = generated.toList()
      ..sort((a, b) {
        final price = a.raw.compareTo(b.raw);
        if (price != 0) return price;
        final date = b.date.compareTo(a.date);
        return date != 0 ? date : b.time.compareTo(a.time);
      });
    for (final e in b.records.values) {
      final remaining = targets[e.categoryId];
      if (remaining == null ||
          e.unit != 'CNY' ||
          e.flow != Flow.expense ||
          dateAt(e.day).month != month) {
        continue;
      }
      targets[e.categoryId] = (remaining.$1 - 1, remaining.$2 - e.raw);
    }
    final chosen = <_TicketSlot, String>{};
    final residuals = <String, int>{};
    for (final category in targets.entries) {
      var (n, left) = category.value;
      while (n > 0 && free.isNotEmpty) {
        final index = _nearest(free, left, n);
        final e = free.removeAt(index);
        chosen[e] = category.key;
        left -= e.raw;
        n--;
      }
      if (left != 0) residuals[category.key] = left;
    }
    // Nearest prices leave a few cents in either direction. Redistribute
    // only within one day, never touching authored purchases. Prefer one
    // wallet; if a day has only one ticket on it, offset the wallet shift
    // between meals on another day. Keep the template price searchable.
    final amounts = <_TicketSlot, int>{};
    int price(_TicketSlot e) => amounts[e] ?? e.raw;
    bool valid(int value) => value >= 250 && value != 1590;
    int moved = 0;
    void distribute(
      Iterable<_TicketSlot> items,
      int delta, {
      bool cross = false,
    }) {
      for (final same in const [true, false]) {
        if (cross && same) continue;
        for (final from in items) {
          if (!valid(price(from) + delta)) continue;
          for (final to in free) {
            if (from.date != to.date ||
                from == to ||
                (from.account == to.account) != same ||
                !valid(price(to) - delta)) {
              continue;
            }
            amounts[from] = price(from) + delta;
            amounts[to] = price(to) - delta;
            if (!same) moved += from.account == wechat ? delta : -delta;
            return;
          }
        }
      }
      throw StateError('示例分类分配不完整');
    }

    for (final r in residuals.entries) {
      distribute(chosen.keys.where((e) => chosen[e] == r.key), r.value);
    }
    if (moved != 0) {
      distribute(free.where((e) => e.account == wechat), -moved, cross: true);
      if (moved != 0) throw StateError('示例账户分配不完整');
    }
    for (final slot in generated) {
      final cat = chosen[slot] ?? 'food';
      final e = (
        date: slot.date,
        time: slot.time,
        account: slot.account,
        raw: price(slot),
      );
      final d = e.date;
      String either(String a, String b) => (d + e.raw).isOdd ? a : b;
      final name = switch (cat) {
        'coffee' => e.raw < 1600 ? '瑞幸咖啡' : either('Manner', '星巴克'),
        'train' => e.raw < 660 ? (e.raw < 300 ? '公交' : '地铁') : '滴滴出行',
        'daily' => e.raw < 2400 ? '便利店' : either('盒马', '永辉超市'),
        'market' => either('淘宝', '京东'),
        'music' => e.raw > 8000 ? '演出门票' : '电影票',
        'gift' => '生日礼物',
        'fitness' => '运动课程',
        'doctor' => '大药房',
        'learning' => '书店',
        _ when e.raw >= 7000 => either('朋友聚餐', '海底捞'),
        _ when e.time.compareTo('11:00') < 0 => '早餐',
        _ when e.time.compareTo('14:00') < 0 => either('美团', '饿了么'),
        _ => either('晚餐', '牛肉面'),
      };
      final detail = name == '美团' || name == '饿了么' ? '外卖' : '';
      b.add(_row(month, d, e.time, name, cat, e.raw, e.account, detail));
    }
  }

  // For a final pair, try two complementary ticket sizes. The input is
  // sorted by price, so finding a close pair takes a single pass.
  int _nearest(List<_TicketSlot> prices, int budget, int count) {
    int index = 0, best = maxUnits;
    for (int i = 0, j = prices.length - 1; i < prices.length;) {
      final pair = count == 2 && prices.length >= 2;
      if (pair && i >= j) break;
      final diff =
          (pair ? prices[i].raw + prices[j].raw : prices[i].raw * count) -
          budget;
      if (diff.abs() < best) {
        index = i;
        best = diff.abs();
      }
      if (diff == 0) break;
      if (diff < 0) {
        i++;
      } else if (pair) {
        j--;
      } else {
        break;
      }
    }
    return index;
  }

  List<_TicketSlot> _routine(int m, int d, int n, int budget, String account) {
    final secondary = account == wechat;
    if (n < 0 || n > 7 || budget < n * 250 || n == 0 && budget != 0) {
      throw StateError('示例日期分配不完整 $m/$d $account $n $budget');
    }
    if (n == 0) return [];
    final seed = m * 117 + d * 53 + (secondary ? 17 : 0);
    final entries = <_TicketSlot>[];
    var remaining = budget;
    void part(int hour, int value) {
      final ix = entries.length;
      final time = '${two(hour)}:${two((seed + ix * 41) % 60)}';
      var price = math.min(value, remaining - 250 * (n - ix - 1));
      // Reserve the template price for the separately authored coffee stops.
      if (price == 1590) price -= 20;
      if (ix == n - 2 && remaining - price == 1590) price -= 10;
      remaining -= price;
      entries.add((date: d, time: time, raw: price, account: account));
    }

    if (n >= 3) {
      if (secondary) {
        part(10, 1020 + seed % 49 * 10);
      } else {
        part(7, 640 + seed % 52 * 10);
      }
    }
    if (n >= 2) {
      if (secondary) {
        part(16, 960 + seed % 125 * 10);
      } else {
        part(8, 300 + seed % 4 * 100);
      }
    }
    if (n >= 4) part(12, 1760 + seed % 202 * 10);
    if (n >= 5) part(14, 980 + seed % 131 * 10);
    if (n >= 6) part(18, 300 + seed % 4 * 100);
    if (n >= 7) part(19, 2400 + seed % 252 * 10);
    final hour = secondary
        ? 19
        : n == 1
        ? 10
        : 20;
    entries.add((
      date: d,
      time: '$hour:${two((seed + 9) % 60)}',
      raw: remaining,
      account: account,
    ));
    return entries;
  }
}

// Extra history is generated only while creating a sample, or on an explicit
// request for a legacy demo. Opening a saved book never runs this generator.
extension ShowcaseHistory on LedgerBook {
  static const _marker = 'sample.history.v1';

  Set<int> get _missingSampleMonths {
    final months = <int>{};
    for (var i = 0; i < 30; i++) {
      final m = DateTime(2024, i + 1);
      if (m.isAfter(today)) break;
      months.add(m.year * 100 + m.month);
    }
    for (final day in postedDays) {
      final d = dateAt(day);
      months.remove(d.year * 100 + d.month);
      if (months.isEmpty) break;
    }
    return months;
  }

  bool get canFillSampleHistory =>
      demo &&
      options[_marker] != true &&
      options['autoFrom'] == '2026-07-01' &&
      card(_Showcase.bank) != null &&
      card(_Showcase.ali) != null &&
      _missingSampleMonths.isNotEmpty;

  // Run on a detached copy before committing via Library.replace. Skip whole
  // occupied months: a deleted or edited receipt must never be recreated.
  bool fillSampleHistory() => canFillSampleHistory && _addSampleMonths();

  bool _addSampleMonths({bool fresh = false}) {
    final missing = _missingSampleMonths;
    final rows = <Entry>[];
    for (final m in missing) {
      final end = math.min(0, dayOffset(DateTime(m ~/ 100, m % 100 + 1, 0)));
      for (
        var day = dayOffset(DateTime(m ~/ 100, m % 100));
        day <= end;
        day++
      ) {
        _sampleDay(rows, day);
      }
    }
    if (fresh) {
      final monthStart = dayOffset(DateTime(today.year, today.month));
      for (var day = dayOffset(sampleDay) + 1; day <= 0; day++) {
        // A device clock far in the future must not overflow the journal.
        if (day < -3650 && dateAt(day).day != 5) continue;
        _sampleDay(rows, day, currentMonth: day >= monthStart);
      }
    }
    if (rows.isEmpty) return false;
    _checkBatch(rows);
    for (final row in rows) {
      _insert(row);
    }
    options[_marker] = true;
    return true;
  }

  void _sampleDay(Entries rows, int day, {bool currentMonth = false}) {
    final date = dateAt(day);
    final y = date.year, m = date.month, d = date.day;
    final key = y * 10000 + m * 100 + d;
    final rng = math.Random(key);
    int pick(int count) => rng.nextInt(count);
    String choose(List<String> items) => items[pick(items.length)];
    final weekend = date.weekday >= DateTime.saturday;
    final travel = (m == 5 || m == 10) && d <= 3;
    var slot = 0;
    void post(
      int hour,
      String id,
      String title,
      int fen, {
      bool income = false,
    }) {
      final c = category(id);
      final code = 'sample-$key-${slot++}';
      final time = '${two(hour)}:${two(pick(60))}';
      // Custom categories in an edited demo always take precedence.
      if (c == null || c.hidden || c.income != income) return;
      // Historical imports have no wallet link. Only new purchases this
      // month extend the active bank and wallet statements on a fresh demo.
      final account = !currentMonth || income
          ? ''
          : switch (id) {
              'home' || 'phone' || 'trip' => _Showcase.bank,
              'train' || 'coffee' || 'market' => _Showcase.ali,
              _ => _Showcase.wechat,
            };
      rows.add(
        Entry(
          day,
          time,
          title,
          fen,
          c.icon,
          id: code,
          categoryId: id,
          flow: income ? Flow.income : Flow.expense,
          account: account,
        ),
      );
    }

    if (d == 5) {
      post(9, 'pay', '工资', switch (y) {
        2024 => 1635000,
        2025 => 1750000,
        _ => 1860000,
      }, income: true);
    }
    if (d == 8) {
      post(
        9,
        'home',
        '房租',
        y < 2025
            ? 380000
            : y == 2025
            ? 400000
            : 420000,
      );
    }
    if (d == 15) {
      post(
        17,
        'home',
        '水电燃气',
        12300 + pick(6800) + (m >= 6 && m <= 9 ? 9200 : 0),
      );
    }
    if (d == 21) post(10, 'phone', '中国移动', 8900);
    if (d == 18 && m.isEven) {
      post(14, 'freelance', '设计稿费', 68000 + pick(19) * 5000, income: true);
    }
    if (d == 25 && m == 12) {
      post(15, 'bonus', '年终奖', 380000 + pick(20) * 10000, income: true);
    }
    if (d == 28) post(11, 'interest', '理财收益', 1600 + pick(1900), income: true);

    if (travel) {
      if (d == 1) post(7, 'trip', '高铁票', 16400 + pick(28) * 500);
      if (d == 2) post(10, 'trip', '景区门票', 6000 + pick(10) * 1000);
      post(12, 'food', '当地小吃', 2350 + pick(5100));
      if (d == 3) post(18, 'trip', '返程车票', 15300 + pick(26) * 500);
      if (d < 3) post(19, 'trip', '酒店住宿', 23900 + pick(26) * 1000);
      return;
    }

    if (m == 1 && d == 1) post(10, 'gift', '新年礼物', 12800 + pick(28) * 1000);
    if (m == 2 && d == 14) post(17, 'gift', '鲜花', 9800 + pick(7) * 1000);
    if (m == 6 && d == 18 || m == 11 && d == 11) {
      post(20, 'market', '京东', 36900 + pick(64) * 1000);
    }
    if (pick(4) != 0) post(weekend ? 9 : 7, 'food', '早餐', 550 + pick(21) * 50);
    if (!weekend && pick(5) != 0) post(8, 'train', '地铁', 300 + pick(4) * 100);
    if (!weekend || pick(3) != 0) {
      post(
        12,
        'food',
        choose(const ['午餐', '牛肉面', '美团', '饿了么', '轻食']),
        1580 + pick(2700),
      );
    }
    if (pick(3) == 0) {
      post(
        14,
        'coffee',
        choose(const ['瑞幸咖啡', 'Manner', '喜茶']),
        990 + pick(15) * 100,
      );
    }
    if (weekend && pick(2) == 0) {
      post(
        16,
        'daily',
        choose(const ['盒马', '永辉超市', '水果店']),
        3260 + pick(17800),
      );
    }
    if (pick(4) == 0) post(18, 'train', '滴滴出行', 1240 + pick(3200));
    if (m == 12 && d == 31) {
      post(19, 'food', '跨年聚餐', 12600 + pick(14) * 1000);
    } else if (weekend && pick(3) == 0) {
      post(19, 'food', choose(const ['火锅', '烤肉', '朋友聚餐']), 8100 + pick(12400));
    } else {
      post(
        19,
        'food',
        choose(const ['晚餐', '晚餐', '沙县小吃', '小炒', '米粉']),
        1690 + pick(3500),
      );
    }
    if (pick(4) == 0) {
      final (category, title, base) = const [
        ('fitness', '羽毛球馆', 3600),
        ('music', '电影票', 3400),
        ('market', '淘宝', 5900),
        ('daily', '便利店', 800),
        ('learning', '书店', 3900),
        ('doctor', '药店', 1700),
      ][pick(6)];
      post(20, category, title, base + pick(base));
    }
  }
}
