part of 'main.dart';

// Plain abbreviations and system pictograms. These are palette and search
// metadata, never downloaded brand graphics. Indices are stable in backups.
typedef _Issuer = (String, String, String, int, IconData);
const _issuers = <_Issuer>[
  ('工商银行', '工行 icbc 工商', '工', 0xffc20b1a, Icons.account_balance_rounded),
  ('农业银行', '农行 abc 农业', '农', 0xff128c81, Icons.eco_outlined),
  ('建设银行', '建行 ccb 建设', '建', 0xff0a58a2, Icons.account_balance_rounded),
  ('中国银行', '中行 boc 中银', '中', 0xffb41633, Icons.public),
  ('招商银行', '招行 cmb 招商', '招', 0xffd91b35, Icons.account_balance_outlined),
  ('交通银行', '交行 bcm bocom 交通', '交', 0xff174376, Icons.account_balance_outlined),
  ('邮储银行', '邮储 psbc 邮政', '邮', 0xff107550, Icons.mail_outline_rounded),
  ('平安银行', '平安 pab', '平', 0xfff15b28, Icons.shield_outlined),
  ('浦发银行', '浦发 spdb', '浦', 0xff38559c, Icons.credit_card_rounded),
  ('兴业银行', '兴业 cib', '兴', 0xff336fcd, Icons.credit_card_rounded),
  ('中信银行', '中信 citic', '信', 0xffd82b1e, Icons.credit_card_rounded),
  ('光大银行', '光大 ceb', '光', 0xff9047ab, Icons.sunny),
  ('民生银行', '民生 cmbc', '民', 0xff1082ab, Icons.credit_card_rounded),
  ('广发银行', '广发 cgb', '广', 0xffd92132, Icons.credit_card_rounded),
  ('微众银行', '微众 webank', '微', 0xff303e66, Icons.credit_card_rounded),
  ('网商银行', '网商 mybank', '网', 0xff0a9de4, Icons.storefront_rounded),
  ('汇丰银行', '汇丰 hsbc', '汇', 0xffc32124, Icons.language_rounded),
  ('现金', 'cash 纸币 现钞', '', 0xff747887, Icons.account_balance_wallet_outlined),
  ('支付宝', 'alipay 支付宝 zfb', '支', 0xff1379fe, Icons.payments_outlined),
  ('微信支付', '微信 wechat wx 零钱', '', 0xff11bb65, Icons.forum_rounded),
  ('云闪付', '云闪付 unionpay up', '云', 0xffea3c28, Icons.cloud_rounded),
  ('京东金融', '京东 jd 白条', '京', 0xffd8933a, Icons.shopping_cart_outlined),
  ('QQ', 'qq 钱包', 'Q', 0xff28282a, Icons.chat_bubble_outline_rounded),
  ('PayPal', 'paypal 贝宝', 'PP', 0xff2851bd, Icons.payment_rounded),
  ('Apple Pay', '苹果 pay', '', 0xff39383f, Icons.wallet_rounded),
  ('Google Pay', '谷歌 pay', 'G', 0xff4180e4, Icons.wallet_rounded),
  ('Wise', 'wise', 'W', 0xff459821, Icons.swap_horiz_rounded),
  ('欧易', 'okx 币', '', 0xff151519, Icons.grid_view_rounded),
  ('Plasma', 'plasma 卡', '', 0xff242126, Icons.blur_circular_outlined),
  (
    'App Store',
    '苹果商店 apple store 美国区 土耳其区',
    '',
    0xff208ffa,
    Icons.apps_rounded,
  ),
  ('Visa', 'visa 维萨', 'V', 0xff1039b8, Icons.credit_card_rounded),
  ('Mastercard', '万事达 master', 'M', 0xffc53c26, Icons.credit_card_rounded),
  (
    '美国运通',
    'amex american express',
    'AE',
    0xff0b7ec4,
    Icons.credit_card_rounded,
  ),
  ('JCB', 'jcb', 'J', 0xff0d8468, Icons.credit_card_rounded),
];
int _issuerMatch(String name) {
  final q = name.trim().toLowerCase();
  if (q.length < 2) return -1;
  final i = _issuers.indexWhere(
    (v) =>
        q.contains(v.$1.toLowerCase()) ||
        v.$2.split(' ').any((x) => x.length >= 2 && q.contains(x)),
  );
  return i < 0 ? -1 : i + 16;
}

// Icon numbers 16–32 are part of the backup format. Additional banks use
// their stored name, never their position in the changing brand directory.
final _banks = _bankDirectory();
Map<String, ({int icon, String search})> _bankDirectory() {
  final result = <String, ({int icon, String search})>{};
  final included = <String>{};
  for (var i = 16; i <= 32; i++) {
    final issuer = _issuers[i - 16];
    final brand = matchBrand(issuer.$1);
    if (brand != null) included.add(brand.id);
    result[issuer.$1] = (
      icon: i,
      search:
          '${issuer.$1} ${issuer.$2} ${brand?.name ?? ''} ${brand?.aliases ?? ''}'
              .toLowerCase(),
    );
  }
  for (final brand in commonBrands) {
    final name = brand.name;
    if (included.contains(brand.id) ||
        !(name.endsWith('银行') || name.endsWith('农信') || name.endsWith('农商'))) {
      continue;
    }
    result[name] = (icon: 33, search: '$name ${brand.aliases}'.toLowerCase());
  }
  return result;
}

int _bankIcon(String name) => _banks[name]?.icon ?? 33;

// A legacy account has no issuer field. Do not confuse a nickname such as
// “交通费” or “平安出行” with a bank, or write a guess back to an old book.
String _legacyBank(Account a) {
  if (!a.type.isBankCard) return '';
  if (a.icon >= 16 && a.icon <= 32) return _issuers[a.icon - 16].$1;
  final label = a.name.split(' · ').first.trim().toLowerCase();
  for (final bank in _banks.entries) {
    if (label.contains(bank.key)) return bank.key;
    for (final alias in bank.value.search.split(' ')) {
      if (alias.length < 2) continue;
      if ((alias.endsWith('行') && label.startsWith(alias)) ||
          (label == alias && RegExp(r'^[a-z]+$').hasMatch(alias))) {
        return bank.key;
      }
    }
  }
  return '';
}

class _BankLogo extends StatelessWidget {
  const _BankLogo(this.name, this.size);
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final index = _bankIcon(name);
    if (index != 33) return _Mark(index, size);
    final fallback =
        _localBadge(context, name, size, initial: true) ?? _Mark(33, size);
    return autoMark(context, name, size, fallback) ?? fallback;
  }
}

String _accountTypeLabel(AccountType type) => switch (type) {
  AccountType.payLater => '花呗白条',
  AccountType.store => 'Apple Store',
  _ => type.label,
};

class _Mark extends StatelessWidget {
  const _Mark(
    this.index,
    this.size, {
    this.photo = '',
    this.brandName = '',
    this.tint,
    this.clipGlyph = true,
  });
  final int index;
  final double size;
  final String photo, brandName;
  final Color? tint;
  final bool clipGlyph;
  @override
  Widget build(BuildContext context) {
    final info = index >= 16 && index < 16 + _issuers.length
        ? _issuers[index - 16]
        : null;
    final tone = info == null
        ? tint ?? const Color(0xff6a707f)
        : Color(info.$4);
    final letters = info?.$3 ?? '';
    final graphic = info?.$5 ?? _bankIcons[index % _bankIcons.length];
    final fallback = letters.isEmpty
        ? Icon(graphic, size: size * .57, color: Colors.white)
        : Text(
            letters,
            style: type(
              size * (letters.length == 1 ? .56 : .38),
              weight: FontWeight.w800,
              color: Colors.white,
              height: 1,
            ),
          );
    final fallbackMark = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      // A regular wallet glyph fits within the inner circle. Keep clipping
      // uploaded images and larger accessibility text regardless of context.
      clipBehavior:
          clipGlyph ||
              photo.isNotEmpty ||
              MediaQuery.textScalerOf(context).scale(size * .56) > size * .60
          ? Clip.antiAlias
          : Clip.none,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: photo.isEmpty ? tone : Colors.white,
        border: photo.isEmpty
            ? Border.all(
                color: Colors.white.withValues(alpha: .92),
                width: math.max(.85, size * .072),
              )
            : null,
      ),
      child: photo.isEmpty
          ? FittedBox(fit: BoxFit.scaleDown, child: fallback)
          : ClipOval(
              child: Image(
                image: _BookImage(photo),
                excludeFromSemantics: true,
                fit: BoxFit.cover,
                width: size,
                height: size,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => fallback,
              ),
            ),
    );
    final mark = _MarkShadow(size, radius: .5, child: fallbackMark);
    if (photo.isNotEmpty) return mark;
    final label = info == null || index == 33 ? brandName : info.$1;
    return autoMark(context, label, size, mark) ?? mark;
  }
}

extension _FindMark on _OverviewState {
  Future<String?> chooseBank(String current) {
    var input = '';
    return receiptPanel<String>(
      (context) => StatefulBuilder(
        builder: (ctx, update) {
          final key = input.toLowerCase();
          final choices = [
            if (current.isNotEmpty &&
                !_banks.containsKey(current) &&
                current.toLowerCase().contains(key))
              current,
            for (final bank in _banks.entries)
              if (bank.value.search.contains(key)) bank.key,
          ];
          final custom =
              input.isNotEmpty &&
              input.length <= 48 &&
              !choices.contains(input);
          final extra = custom || input.isEmpty;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _ReceiptGrip(),
              Text(
                ctx.english ? 'Bank' : '银行',
                style: type(18, weight: strong),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                child: TextField(
                  key: const Key('bank-search'),
                  autocorrect: false,
                  enableIMEPersonalizedLearning: false,
                  hintLocales: ctx.writingLocales,
                  maxLength: 48,
                  onChanged: (v) => update(() => input = v.trim()),
                  decoration: InputDecoration(
                    hintText: ctx.english
                        ? 'Bank name or abbreviation'
                        : '搜索或填写银行名称',
                    hintStyle: type(14, color: ctx.secondary),
                    counterText: '',
                    errorText: input.length > 48
                        ? (ctx.english ? 'Name too long' : '银行名称过长')
                        : null,
                    filled: true,
                    fillColor: ctx.sheet,
                    prefixIcon: const Icon(Icons.search_rounded, size: 19),
                    border: OutlineInputBorder(
                      borderSide: BorderSide.none,
                      borderRadius: BorderRadius.circular(24),
                    ),
                  ),
                ),
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 17),
                  itemCount: choices.length + (extra ? 1 : 0),
                  itemBuilder: (context, i) {
                    if (input.isEmpty && i == 0) {
                      return _ChoiceItem(
                        ctx.english ? 'None' : '不选',
                        '',
                        current.isEmpty,
                        () => Navigator.pop(ctx, ''),
                        key: const Key('bank-clear'),
                        mark: Icon(
                          Icons.block_rounded,
                          size: 30,
                          color: ctx.secondary,
                        ),
                      );
                    }
                    if (custom && i == choices.length) {
                      return _ChoiceItem(
                        ctx.english ? 'Use “$input”' : '使用「$input」',
                        '',
                        false,
                        () => Navigator.pop(ctx, input),
                        key: const Key('bank-custom'),
                        mark: Icon(
                          Icons.add_rounded,
                          size: 30,
                          color: ctx.link,
                        ),
                      );
                    }
                    final name = choices[input.isEmpty ? i - 1 : i];
                    final id = _bankIcon(name);
                    return _ChoiceItem(
                      name,
                      '',
                      current == name,
                      () => Navigator.pop(ctx, name),
                      key: Key('bank-pick-${id == 33 ? name : id}'),
                      mark: _BankLogo(name, 30),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<Object?> marks(int selected) async {
    String q = '';
    return receiptPanel<Object>(
      (context) => StatefulBuilder(
        builder: (ctx, update) {
          final groups = [
            ('银行', 16, 33),
            ('钱包和支付', 33, 46),
            ('卡组织', 46, 50),
            ('更多图标', 0, 16),
          ];
          final key = q.trim().toLowerCase();
          final output = <Widget>[];
          for (final (title, lo, hi) in groups) {
            final choices = [
              for (int id = lo; id < hi; id++)
                if (key.isEmpty ||
                    id >= 16 &&
                        '${_issuers[id - 16].$1} ${_issuers[id - 16].$2}'
                            .toLowerCase()
                            .contains(key))
                  id,
            ];
            if (choices.isEmpty) continue;
            output.add(
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 18, 0, 8),
                child: Text(
                  title,
                  style: type(13, weight: strong, color: ctx.secondary),
                ),
              ),
            );
            output.add(
              LayoutBuilder(
                builder: (context, c) {
                  final cols = c.maxWidth < 284 ? 4 : 5;
                  return Wrap(
                    runSpacing: 9,
                    children: [
                      for (final id in choices)
                        GestureDetector(
                          key: Key('issuer-$id'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => Navigator.pop(ctx, id),
                          child: SizedBox(
                            width: c.maxWidth / cols,
                            child: Column(
                              children: [
                                _IconBorder(
                                  picked: id == selected,
                                  child: _Mark(id, 42),
                                ),
                                if (id >= 16) ...[
                                  const SizedBox(height: 2),
                                  SizedBox(
                                    height: 18,
                                    child: fitText(
                                      _issuers[id - 16].$1,
                                      type(
                                        11.5,
                                        color: id == selected
                                            ? ctx.text
                                            : ctx.secondary,
                                        weight: id == selected
                                            ? strong
                                            : FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            );
          }
          final cache = brandStore;
          if (cache != null) {
            final hits = findBrands(q);
            if (hits.isNotEmpty) {
              output.insert(
                0,
                _ServiceRow(
                  key.isEmpty ? '浏览全部品牌图标' : '查看匹配的品牌',
                  () async {
                    FocusScope.of(ctx).unfocus();
                    final chosen = await browseBrands(
                      cache,
                      pick: true,
                      initial: q,
                    );
                    if (ctx.mounted && chosen != null) {
                      Navigator.of(ctx).pop(chosen);
                    }
                  },
                  value: '${hits.length} 个',
                  icon: Icons.grid_view_rounded,
                ),
              );
            }
          }
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _ReceiptGrip(),
              Text('选图标', style: type(18, weight: strong)),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 15,
                ),
                child: TextField(
                  key: const Key('issuer-search'),
                  autocorrect: false,
                  enableIMEPersonalizedLearning: false,
                  hintLocales: ctx.writingLocales,
                  onChanged: (v) => update(() => q = v),
                  decoration: InputDecoration(
                    hintText: '银行、钱包或缩写',
                    hintStyle: type(14, color: ctx.secondary),
                    filled: true,
                    fillColor: ctx.sheet,
                    prefixIcon: const Icon(Icons.search_rounded, size: 19),
                    border: OutlineInputBorder(
                      borderSide: BorderSide.none,
                      borderRadius: BorderRadius.circular(24),
                    ),
                  ),
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(15, 0, 15, 25),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  children: output.isEmpty ? [emptyMessage('没有找到图标')] : output,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _IconBorder extends StatelessWidget {
  const _IconBorder({required this.picked, required this.child});
  final bool picked;
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(15),
      border: Border.all(
        color: picked ? context.link : Colors.transparent,
        width: 2,
      ),
    ),
    child: child,
  );
}

String _accountSubtitle(Account a) =>
    [_accountTypeLabel(a.type), if (a.showTail) a.tail].join('  ·  ');
