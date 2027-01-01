part of 'main.dart';

class _CardDraft {
  _CardDraft(this.old, AccountType? preset, String code, LedgerBook book)
    : name = old?.name ?? '',
      bank = old == null ? '' : old.bank,
      tail = old?.tail ?? '',
      note = old?.note ?? '',
      sourceType = old?.type ?? preset ?? AccountType.bank,
      type = old?.type ?? preset ?? AccountType.bank,
      currency = old?.unit ?? code,
      style = old?.style ?? 4,
      icon = old?.icon ?? 33,
      emblem = old?.emblem ?? '',
      cardImage = old?.cardImage ?? '',
      network = old?.network ?? CardNetwork.none,
      track = old?.track ?? true,
      included = old?.included ?? true,
      limit = old?.limit ?? 0,
      due = old?.dueDay ?? 0,
      balance = old == null
          ? 0
          : old.opening + (book.computeChanges()[old.id] ?? 0) {
    if (old != null) {
      manual =
          emblem.isNotEmpty ||
          (icon != 0 && icon != 33 && icon != _bankIcon(shownBank));
    }
  }

  String? bank;
  late final String inferredBank = old == null ? '' : _legacyBank(old!);
  String get shownBank => bank ?? inferredBank;
  // If an old card was identified only by its name, retain that identity
  // when the user replaces the name. A routine save remains byte-compatible.
  bool get keepIssuerOnRename =>
      bank == null &&
      inferredBank.isNotEmpty &&
      name.trim().isNotEmpty &&
      old!.name != name.trim();
  String get labelBase => name.trim().isEmpty ? shownBank : name;
  int get shownIcon => bank == null && !manual && shownBank.isNotEmpty
      ? _bankIcon(shownBank)
      : icon;

  void useBank(String choice) {
    final previous = shownBank;
    if (name.trim().isEmpty || (name == previous && choice.isNotEmpty)) {
      name = choice;
    }
    bank = choice;
    if (!manual) icon = _bankIcon(choice);
  }

  void restoreIcon() {
    emblem = '';
    manual = false;
    icon = _bankIcon(shownBank);
  }

  final Account? old;
  String name, tail, note, currency, emblem, cardImage;
  CardNetwork network;
  final AccountType sourceType;
  AccountType type;
  int style, icon, balance, limit, due;
  bool track, included;
  bool changed = false, manual = false, adjusted = false, leaving = false;
  bool enteredBalance = false, enteredLimit = false;
  bool get debit => type.debtLike;
  Account describe(String id, {int? opening, String? label}) => Account(
    id,
    label ?? labelBase.trim(),
    opening ?? balance,
    exactOpening: old?.unit == currency && old?.opening == (opening ?? balance)
        ? old?.exactOpening
        : null,
    tail: tail.trim(),
    style: style,
    unit: currency,
    icon: keepIssuerOnRename ? shownIcon : icon,
    emblem: emblem,
    cardImage: cardImage,
    network: network,
    bank: keepIssuerOnRename ? inferredBank : bank,
    track: track,
    included: included,
    type: type,
    limit: debit ? limit : 0,
    dueDay: debit ? due : 0,
    note: note,
    archived: old?.archived ?? false,
    origin: old?.origin ?? '',
    principal: old?.principal ?? 0,
  );
}

extension _IssueCard on _OverviewState {
  Future<Account?> createPass({
    Account? old,
    AccountType? preset,
    String initialCurrency = 'CNY',
    _CardDraft? resume,
  }) async {
    if (old != null && old.type.receivableOrDebt) {
      return editLoanRecord(old);
    }
    final draft = resume ?? _CardDraft(old, preset, initialCurrency, book);
    if (draft.old != null && !book.accounts.contains(draft.old)) {
      notice('账户已更新，请重新打开');
      return null;
    }
    final result = await surface<Account>(
      (ctx) => _AccountEditor(this, draft),
      routeName: 'edit-card',
    );
    if (!mounted) return null;
    if (result == null && draft.changed && !draft.leaving) {
      tell(
        '刚填的还没存',
        symbol: Icons.receipt_long_outlined,
        label: '接着填',
        action: () {
          if (mounted) createPass(resume: draft);
        },
      );
    }
    return result;
  }

  Future<String?> selectCardMoney(String current) {
    String filter = '';
    return receiptPanel<String>(
      (context) => StatefulBuilder(
        builder: (ctx, update) {
          final codes = currencies.entries
              .where(
                (c) => '${c.key} ${c.value} ${symbolOf(c.key)}'
                    .toLowerCase()
                    .contains(filter),
              )
              .toList();
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _ReceiptGrip(),
              Text('选择币种', style: type(18, weight: strong)),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                child: TextField(
                  onChanged: (s) =>
                      update(() => filter = s.trim().toLowerCase()),
                  key: const Key('bank-currency-search'),
                  autocorrect: false,
                  enableIMEPersonalizedLearning: false,
                  hintLocales: ctx.writingLocales,
                  decoration: InputDecoration(
                    hintText: '名称或代码',
                    filled: true,
                    fillColor: ctx.sheet,
                    prefixIcon: const Icon(Icons.search_rounded),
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
                  itemCount: codes.length,
                  itemBuilder: (context, i) {
                    final code = codes[i].key;
                    final rate = book.rate(code);
                    return _ChoiceItem(
                      '${codes[i].value}  $code',
                      code == current
                          ? '现在用的'
                          : rate == null
                          ? '没有报价，可稍后设置'
                          : '1 $code ≈ ¥${rawUnits(rate, 6)}',
                      code == current,
                      () => Navigator.pop(context, code),
                      mark: SizedBox.square(
                        dimension: 33,
                        child: fitText(
                          symbolOf(code),
                          type(19, weight: strong),
                        ),
                      ),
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

  Future<void> closeCard(Account a, BuildContext ctx) async {
    final linked = book.hasLinks(a.id);
    if (linked &&
        book.plans.values.any(
          (e) => e.involves(a.id) && !e.paused && book.nextDue(e) != null,
        )) {
      notice('请先暂停或更换用这张卡的账单');
      return;
    }
    final verb = linked ? '归档' : '删除';
    final ok = await archiveConfirm(
      '$verb这个账户？',
      linked ? '保留流水和净资产设置，不再用于新账。' : '${a.name} 没有关联流水。移除后，余额也会从净资产扣除。',
      verb,
      caution: true,
    );
    if (!ok || !mounted || !ctx.mounted) return;
    final index = book.accounts.indexOf(a);
    if (index < 0 || book.hasLinks(a.id) != linked) {
      notice('账户已有变动，请重试');
      return;
    }
    final oldTemplateIds = book.templates
        .where((q) => q.active && q.entry.involves(a.id))
        .map((t) => t.entry.id)
        .toSet();
    mutate(() {
      if (linked) {
        a.archived = true;
        for (final q in book.templates) {
          if (oldTemplateIds.contains(q.entry.id)) q.active = false;
        }
      } else {
        book.accounts.remove(a);
      }
      unveiled.remove(a.id);
      if (account == a.id) account = null;
    });
    Navigator.pop(ctx);
    notice(
      '已$verb${a.name}',
      undo: () {
        if (!mounted || !linked && book.accounts.any((c) => c.name == a.name)) {
          return;
        }
        mutate(() {
          if (linked) {
            a.archived = false;
            for (final q in book.templates) {
              if (oldTemplateIds.contains(q.entry.id)) q.active = true;
            }
          } else {
            book.accounts.insert(index.clamp(0, book.accounts.length), a);
          }
        });
      },
    );
  }
}

class _AccountEditor extends StatefulWidget {
  const _AccountEditor(this.host, this.draft);
  final _OverviewState host;
  final _CardDraft draft;
  @override
  State<_AccountEditor> createState() => _AccountEditorState();
}

class _AccountEditorState extends State<_AccountEditor> {
  _OverviewState get host => widget.host;
  LedgerBook get book => host.book;
  _CardDraft get d => widget.draft;
  bool get sealed => d.old != null && host.covered(d.old!);
  bool get maskBalance => sealed && !d.enteredBalance;
  bool get maskLimit => sealed && !d.enteredLimit;
  String? get accountLabel =>
      book.accountLabel(d.labelBase, d.type, d.tail, editing: d.old);
  late final nameField = TextEditingController(text: d.name);

  @override
  void dispose() {
    nameField.dispose();
    super.dispose();
  }

  bool get linked => d.old != null && book.hasLinks(d.old!.id);
  bool busy = false;
  String? error;
  static const styles = [4, 0, 2, 1, 3, 5, 6, 7, 8, 9];
  // Imported books can distinguish savings and debit. The two have the
  // same posting rules. Show one choice, keeping the original account code
  // even after the user tries another type and switches back.
  List<AccountType> get kinds => {
    d.sourceType == AccountType.debit ? AccountType.debit : AccountType.bank,
    AccountType.credit,
    AccountType.payLater,
    AccountType.virtual,
    AccountType.store,
    AccountType.pocket,
    AccountType.other,
    d.sourceType,
  }.toList();

  bool get cardType => d.type.isBankCard;
  static const iconShelf = [
    33,
    16,
    17,
    18,
    19,
    20,
    21,
    22,
    34,
    35,
    23,
    24,
    25,
    26,
    27,
    28,
    29,
    30,
    31,
    32,
    36,
    37,
    38,
    39,
    40,
    41,
    42,
    46,
    47,
    48,
    49,
    43,
    44,
    45,
  ];

  void update(VoidCallback action) {
    if (mounted) {
      setState(() {
        d.changed = true;
        error = null;
        action();
      });
    }
  }

  void warn(String message) {
    if (mounted) {
      setState(() => error = message);
      host.notice(message);
    }
  }

  void hideKeys() => FocusScope.of(context).unfocus();
  Future<void> balance() async {
    hideKeys();
    final code = d.currency;
    final label = d.debit ? '当前欠款' : '当前余额';
    final n = await host._billAmount(
      code,
      maskBalance
          ? 0
          : d.debit
          ? -d.balance
          : d.balance,
      requireInput: maskBalance,
      signed: true,
      label: label,
      zero: true,
    );
    if (n != null) {
      update(() {
        d.balance = d.debit ? -n : n;
        d.enteredBalance = true;
        d.adjusted = true;
      });
    }
  }

  Future<void> pickPhoto({Brand? brand}) async {
    if (busy) return;
    hideKeys();
    setState(() => busy = true);
    try {
      final String? result;
      if (brand != null) {
        var data = host.brandStore?.slot(brand).value;
        if (data == null) {
          if (!await host.allow(Online.icons) || !mounted) return;
          final job = MarkSearch(host.online);
          try {
            final bytes = await job.brandBytes(brand);
            data = (await prepareMark(
              bytes,
              brand: true,
              keepOriginal: false,
            )).preferred;
          } finally {
            job.cancel();
          }
        }
        result = base64Encode(data);
      } else {
        result = await host.getMark(
          query: d.shownBank.isNotEmpty ? d.shownBank : d.name,
          reset: d.emblem.isNotEmpty,
        );
      }
      if (!mounted || result == null) return;
      final confirmed = result;
      book.validateEmblem(confirmed, replacing: d.old);
      update(() {
        if (confirmed.isEmpty) {
          d.restoreIcon();
        } else {
          d.emblem = confirmed;
          d.manual = true;
        }
      });
    } on FormatException catch (e) {
      warn(e.message);
    } on PlatformException catch (e) {
      warn(e.message ?? '无法打开这张图');
    } catch (_) {
      warn('未能载入图片');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> pickCardImage() async {
    if (busy) return;
    hideKeys();
    setState(() => busy = true);
    try {
      final photo = await device.invokeMethod<String>('pickCardImage');
      if (photo == null || photo.isEmpty || !mounted || !host.mounted) return;
      book.validateCardImage(photo, replacing: d.old);
      update(() => d.cardImage = photo);
    } on FormatException catch (e) {
      warn(e.message);
    } on PlatformException catch (e) {
      warn(e.message ?? '无法打开这张图');
    } catch (_) {
      warn('未能载入图片');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> pickBank() async {
    hideKeys();
    final bank = await host.chooseBank(d.shownBank);
    if (!mounted ||
        bank == null ||
        (bank == d.bank && d.name.trim().isNotEmpty)) {
      return;
    }
    update(() {
      d.useBank(bank);
      if (nameField.text != d.name) nameField.text = d.name;
    });
  }

  Future<void> pickNetwork() async {
    hideKeys();
    final picked = await host.serviceSheet<CardNetwork>(
      (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          host.serviceTitle(ctx.uiLabel('卡组织')),
          for (final network in CardNetwork.values)
            _ChoiceItem(
              ctx.uiLabel(network.label),
              '',
              d.network == network,
              () => Navigator.pop(ctx, network),
              mark: SizedBox(
                width: 50,
                height: 32,
                child: _NetworkName(network, ctx.secondary, inList: true),
              ),
            ),
        ],
      ),
    );
    if (picked != null && picked != d.network) update(() => d.network = picked);
  }

  void chooseIcon(int id) {
    update(() {
      d.emblem = '';
      d.icon = id;
      d.manual = true;
    });
  }

  void chooseCurrency(String code) {
    if (d.currency == code) return;
    if (linked) {
      warn('已有流水或账单，不能更改币种');
      return;
    }
    int nextBalance, nextLimit;
    try {
      final converted = book.convert(d.balance, d.currency, code);
      final limit = book.convert(d.limit, d.currency, code);
      if (converted == null || limit == null) {
        warn('当前金额无法折算，请先设置汇率或清零');
        return;
      }
      nextBalance = converted;
      nextLimit = limit;
      if (nextBalance.abs() > maxUnits || nextLimit > maxUnits) {
        throw const FormatException('折算后金额超出范围');
      }
    } on FormatException catch (e) {
      warn(e.message);
      return;
    }
    update(() {
      d.balance = nextBalance;
      d.limit = nextLimit;
      d.currency = code;
      d.adjusted = true;
    });
  }

  void save() {
    if (busy || !mounted || !host.mounted) return;
    hideKeys();
    final name = accountLabel;
    final prior = d.old;
    if (name == null) {
      warn('请填写不重复的账户名');
      return;
    }
    if (d.tail.isNotEmpty && !RegExp(r'^\d{4}$').hasMatch(d.tail)) {
      warn('尾号填四位数字或留空');
      return;
    }
    if (prior == null && book.accounts.length >= 500) {
      warn('账户已满');
      return;
    }
    if (prior != null && !book.accounts.contains(prior)) {
      warn('账户刚刚有变动，请重新打开');
      return;
    }
    if (prior != null && linked && d.currency != prior.unit) {
      warn('已有流水或账单，不能更改币种');
      return;
    }
    if (d.balance.abs() > maxUnits || d.limit > maxUnits) {
      warn('金额超出范围');
      return;
    }
    try {
      book.validateEmblem(d.emblem, replacing: prior);
      book.validateCardImage(d.cardImage, replacing: prior);
      final position = prior == null ? -1 : book.accounts.indexOf(prior);
      final original = prior?.opening ?? d.balance;
      final next = d.describe(
        prior?.id ?? book.newId('a'),
        opening: linked ? original : d.balance,
        label: name,
      );
      final adjust = linked && d.adjusted && d.track;
      if (!host._validBalance(
        next,
        prior,
        balance: adjust ? d.balance : null,
      )) {
        warn('账户余额超出可折算范围');
        return;
      }
      if (adjust) {
        final oldBalance = original + (book.computeChanges()[next.id] ?? 0);
        final delta = d.balance - oldBalance;
        if (delta.abs() > maxUnits ||
            ((book.convert(delta, d.currency) ?? 0).abs() > maxUnits * 100)) {
          warn('调整后的金额超出范围');
          return;
        }
      }
      host.mutate(() {
        if (position < 0) {
          book.accounts.add(next);
        } else {
          book.accounts[position] = next;
          try {
            if (adjust) {
              book.touch();
              book.correct(next.id, d.balance);
            }
          } catch (_) {
            book.accounts[position] = prior!;
            book.touch();
            rethrow;
          }
        }
        host.unveiled.remove(next.id);
      });
      d.leaving = true;
      Navigator.pop(context, next);
    } on FormatException catch (e) {
      warn(e.message);
    }
  }

  Widget marker(String title) => Semantics(
    header: true,
    child: Text(
      context.uiLabel(title),
      style: type(15, color: context.text, weight: semibold),
    ),
  );

  Widget pill(String label, bool active, VoidCallback tap, {Key? key}) =>
      GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: () {
          hideKeys();
          tap();
        },
        child: TweenAnimationBuilder<double>(
          duration: Duration(milliseconds: host.reduce ? 0 : 160),
          tween: Tween(end: active ? 1 : 0),
          curve: Curves.easeOutCubic,
          builder: (ctx, value, _) => Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(15),
              color: mix(ctx.sheet, ctx.text, value),
            ),
            alignment: Alignment.center,
            child: fitText(
              label,
              type(
                15,
                color: value >= .5 ? ctx.surface : ctx.text,
                weight: semibold,
              ),
            ),
          ),
        ),
      );

  Widget typeChoices() {
    final options = kinds;
    return _ChoiceFold(
      key: const Key('card-type-fold'),
      id: 'card-type',
      reduce: host.reduce,
      selectedIndex: options.indexOf(d.type),
      itemCount: options.length,
      minItemWidth: MediaQuery.textScalerOf(context).scale(15) * 4 + 14,
      itemBuilder: (ctx, i) {
        final opt = options[i];
        return pill(_accountTypeLabel(opt), d.type == opt, () {
          if (d.type == opt) return;
          if (linked && opt.debtLike != d.debit) {
            warn('已有流水，无法更改欠款类型');
            return;
          }
          update(() {
            if (opt.debtLike != d.debit) d.balance = -d.balance;
            d.type = opt;
          });
        }, key: Key('account-kind-${opt.name}'));
      },
    );
  }

  // The currency sheet is already the complete selector. Keep its entry
  // visible alongside the current code even on a narrow screen.
  Widget currencyChoices() => LayoutBuilder(
    builder: (ctx, box) {
      final em = MediaQuery.textScalerOf(ctx).scale(15);
      final moreWidth = math.max(80.0, em * 4 + 14);
      final room = ((box.maxWidth - moreWidth) / (em * 3 + 22)).floor().clamp(
        1,
        3,
      );
      final codes = const ['CNY', 'USD', 'TRY'].take(room).toList();
      if (!codes.contains(d.currency)) codes.last = d.currency;
      return Row(
        children: [
          for (final code in codes) ...[
            Expanded(
              child: Semantics(
                selected: code == d.currency,
                button: true,
                label: currencies[code],
                child: pill(
                  code,
                  code == d.currency,
                  () => chooseCurrency(code),
                  key: Key('bank-money-$code'),
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          SizedBox(
            width: math.min(box.maxWidth * .56, moreWidth),
            child: Semantics(
              button: true,
              child: pill(ctx.english ? 'More' : '更多币种', false, () async {
                final code = await host.selectCardMoney(d.currency);
                if (mounted && code != null) chooseCurrency(code);
              }, key: const Key('card-more-currencies')),
            ),
          ),
        ],
      );
    },
  );

  Widget field(
    String label,
    String value,
    VoidCallback press, {
    Key? key,
    Widget? mark,
    bool locked = false,
  }) => Semantics(
    button: true,
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(12),
        onTap: press,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: LayoutBuilder(
            builder: (ctx, box) {
              // Let short values stay next to their labels. On narrow screens
              // give longer bank names and balances a full line at large type.
              final em = MediaQuery.textScalerOf(ctx).scale(15.5);
              double units(String s) => s.runes.fold<double>(
                0,
                (sum, rune) => sum + (rune < 128 ? .64 : 1),
              );
              final stack =
                  em * 14 > box.maxWidth &&
                  (em * (units(label) + units(value)) +
                              (mark == null ? 42 : 75) >
                          box.maxWidth ||
                      units(label) * em > box.maxWidth * .45);
              final title = Text(
                label,
                style: type(15, color: ctx.text, weight: semibold),
              );
              final detail = Row(
                mainAxisAlignment: stack
                    ? MainAxisAlignment.start
                    : MainAxisAlignment.end,
                children: [
                  if (mark != null) ...[mark, const SizedBox(width: 8)],
                  Flexible(
                    child: fitText(
                      value,
                      type(15.5, color: ctx.secondary, weight: semibold),
                      alignment: stack
                          ? Alignment.centerLeft
                          : Alignment.centerRight,
                    ),
                  ),
                ],
              );
              return Row(
                children: [
                  if (stack)
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [title, const SizedBox(height: 5), detail],
                      ),
                    )
                  else ...[
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: box.maxWidth * .45),
                      child: title,
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: detail),
                  ],
                  const SizedBox(width: 6),
                  Icon(
                    locked
                        ? Icons.lock_outline_rounded
                        : Icons.chevron_right_rounded,
                    size: locked ? 16 : 19,
                    color: ctx.secondary,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );

  Widget inputBox(
    String initial,
    String hint,
    ValueChanged<String> edit, {
    bool number = false,
  }) => TextFormField(
    initialValue: number ? initial : null,
    controller: number ? null : nameField,
    maxLength: number ? 4 : 48,
    key: Key(number ? 'bank-tail' : 'bank-name'),
    autocorrect: false,
    enableIMEPersonalizedLearning: false,
    hintLocales: number ? null : context.writingLocales,
    inputFormatters: number ? [FilteringTextInputFormatter.digitsOnly] : null,
    keyboardType: number ? TextInputType.number : TextInputType.text,
    textInputAction: number || (!cardType && d.tail.isEmpty)
        ? TextInputAction.done
        : TextInputAction.next,
    onChanged: edit,
    style: type(15.3),
    decoration: InputDecoration(
      counterText: '',
      hintText: hint,
      hintStyle: type(14.6, color: context.secondary),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 19),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      filled: true,
      fillColor: context.sheet,
    ),
  );

  Widget switches(String label, bool on, VoidCallback tap) => Semantics(
    toggled: on,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: tap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Row(
          children: [
            Expanded(
              child: Text(
                context.uiLabel(label),
                style: type(15, weight: semibold),
              ),
            ),
            const SizedBox(width: 13),
            _Toggle(on),
          ],
        ),
      ),
    ),
  );
  Future<void> showPreview() async {
    hideKeys();
    var film = true;
    await host.serviceSheet<void>(
      (ctx) => host.watchPrivacy(
        (context) => StatefulBuilder(
          builder: (ctx, refresh) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              previewPass(preview: film),
              const SizedBox(height: 6),
              switches('预览贴膜', film, () => refresh(() => film = !film)),
            ],
          ),
        ),
      ),
    );
  }

  Widget previewPass({bool preview = false}) {
    final index = d.style % _plastics.length;
    final bottom = _plastics[index].$2;
    final photo = d.cardImage.isNotEmpty && !host.hidden;
    final pale = !photo && _palePlastic(index);
    final ink = pale ? const Color(0xff24354b) : Colors.white;
    final card = d.describe('', label: accountLabel);
    final valid = card.name.isNotEmpty;
    final caption = d.debit ? '欠款' : '余额';
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: AspectRatio(
          key: const Key('pass-preview'),
          aspectRatio: 1 / _passHeight,
          child: LayoutBuilder(
            builder: (context, c) => Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(_passRadius(c.maxWidth)),
                boxShadow: [
                  BoxShadow(
                    color: bottom.withValues(alpha: .33),
                    blurRadius: 23,
                    offset: const Offset(0, 11),
                  ),
                ],
                gradient: _plasticGradient(index),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                children: [
                  if (photo) Positioned.fill(child: _PassPhoto(d, d.cardImage)),
                  if (preview)
                    Positioned.fill(
                      child: CustomPaint(painter: _Laminate(null, null, pale)),
                    ),
                  Positioned.fill(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(19, 17, 19, 19),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              _AccountEmblem(card, 34),
                              const SizedBox(width: 10),
                              Expanded(
                                flex: 3,
                                child: fitText(
                                  valid ? card.name : '账户名称',
                                  type(17.5, color: ink, weight: strong),
                                  alignment: Alignment.centerLeft,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 2,
                                child: fitText(
                                  _accountSubtitle(card),
                                  type(12, color: ink.withValues(alpha: .85)),
                                  alignment: Alignment.centerRight,
                                ),
                              ),
                            ],
                          ),
                          const Spacer(),
                          SizedBox(
                            height: d.network == CardNetwork.none
                                ? 22
                                : (c.maxHeight - 110).clamp(18.0, 34.0),
                            child: Row(
                              children: [
                                Expanded(
                                  child: fitText(
                                    d.track ? caption : '不跟踪余额',
                                    type(13, color: ink.withValues(alpha: .8)),
                                    alignment: Alignment.centerLeft,
                                  ),
                                ),
                                if (d.network != CardNetwork.none) ...[
                                  const SizedBox(width: 8),
                                  Expanded(child: _NetworkName(d.network, ink)),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 4),
                          SizedBox(
                            height: 34,
                            child: d.track
                                ? Amount(
                                    d.balance.abs(),
                                    sign:
                                        d.balance != 0 &&
                                            (d.balance < 0) != d.debit
                                        ? '−'
                                        : '',
                                    unit: d.currency,
                                    hidden:
                                        host.hidden || preview || maskBalance,
                                    size: 31,
                                    color: ink,
                                    align: Alignment.centerLeft,
                                  )
                                : Text('—', style: type(26, color: ink)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // Keep the two actions on a single line. Drop decorative icons, then
  // the group caption, before dropping either action's visible label.
  Widget artActions(
    String title,
    (String, IconData, VoidCallback, String) first,
    (String, IconData, VoidCallback, String) second, {
    (String, VoidCallback, String)? reset,
  }) => LayoutBuilder(
    builder: (ctx, box) {
      final size = MediaQuery.textScalerOf(ctx).scale(14.5);
      final available = box.maxWidth - (reset == null ? 0 : 54);
      final minLabel = (ctx.english ? 6.7 : 4) * size + 10;
      final caption = (ctx.english ? 3.8 : 2) * size + 13;
      final text = (available - 6) / 2 >= minLabel;
      final showTitle = available >= caption + 6 + (text ? minLabel : 48) * 2;
      final cell = (available - 6 - (showTitle ? caption : 0)) / 2;
      Widget action((String, IconData, VoidCallback, String) item) {
        final label = ctx.uiLabel(item.$1);
        final glyph = Icon(item.$2, size: text ? 17 : 22, color: ctx.text);
        final content = Semantics(
          button: true,
          label: text ? null : label,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: item.$3,
            key: Key(item.$4),
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(15),
                color: ctx.sheet,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (!text || cell >= minLabel + 22) ...[
                    glyph,
                    if (text) const SizedBox(width: 5),
                  ],
                  if (text)
                    Flexible(
                      child: Text(
                        label,
                        style: type(14.5, color: ctx.text, weight: semibold),
                        textAlign: TextAlign.center,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
        return Expanded(
          child: text
              ? content
              : Tooltip(
                  message: label,
                  excludeFromSemantics: true,
                  child: content,
                ),
        );
      }

      return Row(
        children: [
          if (showTitle) SizedBox(width: caption, child: marker(title)),
          action(first),
          const SizedBox(width: 6),
          action(second),
          if (reset != null) ...[
            const SizedBox(width: 6),
            SizedBox.square(
              dimension: 48,
              child: IconButton(
                key: Key(reset.$3),
                onPressed: reset.$2,
                tooltip: ctx.uiLabel(reset.$1),
                icon: Icon(Icons.restore_rounded, color: ctx.text),
              ),
            ),
          ],
        ],
      );
    },
  );

  Future<void> findIssuer() async {
    hideKeys();
    final id = await host.marks(d.shownIcon);
    if (!mounted) return;
    if (id is int) chooseIcon(id);
    if (id is Brand) await pickPhoto(brand: id);
  }

  Widget bankIcons() {
    final custom = d.emblem.isNotEmpty;
    final namedBank = d.shownBank.isNotEmpty && _bankIcon(d.shownBank) == 33;
    final picks = <int>[
      if (custom) -1,
      if (!iconShelf.contains(d.shownIcon)) d.shownIcon,
      ...iconShelf,
    ];
    final selected = custom ? -1 : d.shownIcon;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        artActions(
          '图标',
          ('选择图标', LucideIcons.image_plus, pickPhoto, 'card-icon'),
          ('内置图标', Icons.search_rounded, findIssuer, 'card-issuer'),
          reset: custom || d.manual && d.shownBank.isNotEmpty
              ? ('恢复默认', () => update(d.restoreIcon), 'card-icon-reset')
              : null,
        ),
        const SizedBox(height: 10),
        _ChoiceFold(
          key: const Key('card-icons-fold'),
          id: 'card-icons',
          reduce: host.reduce,
          selectedIndex: picks.indexOf(selected),
          itemCount: picks.length,
          minItemWidth: 48,
          spacing: 4,
          maxColumns: 8,
          itemBuilder: (ctx, index) {
            final id = picks[index];
            final photo = id == -1;
            final label = photo
                ? ctx.uiLabel('我的图标')
                : id == 33 && namedBank
                ? d.shownBank
                : id >= 16 && id < 16 + _issuers.length
                ? _issuers[id - 16].$1
                : '图标 ${id + 1}';
            return Semantics(
              label: label,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                key: photo ? const Key('photo-mark') : Key('symbol-$id'),
                onTap: photo
                    ? pickPhoto
                    : id == 33 && namedBank
                    ? () => update(d.restoreIcon)
                    : () => chooseIcon(id),
                child: SizedBox(
                  height: 52,
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: _IconBorder(
                        picked: selected == id,
                        child: photo
                            ? _Mark(33, 40, photo: d.emblem)
                            : id == 33 && namedBank
                            ? _BankLogo(d.shownBank, 40)
                            : _Mark(id, 40),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget finishes() {
    const names = [
      '莓红',
      '松绿',
      '天蓝',
      '石墨',
      '靛蓝',
      '琥珀',
      '珍珠白',
      '桃雾',
      '深海蓝',
      '黑曜',
    ];
    final custom = d.cardImage.isNotEmpty;
    final selected = custom ? -1 : d.style % _plastics.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        artActions(
          '卡面',
          ('预览贴膜', Icons.sticky_note_2_outlined, showPreview, 'card-preview'),
          (
            custom ? '更换卡面' : '相册卡面',
            LucideIcons.image_plus,
            pickCardImage,
            'card-photo',
          ),
          reset: custom
              ? (
                  '恢复预设',
                  () => update(() => d.cardImage = ''),
                  'card-photo-reset',
                )
              : null,
        ),
        const SizedBox(height: 10),
        _ChoiceFold(
          key: const Key('card-styles-fold'),
          id: 'card-styles',
          reduce: host.reduce,
          selectedIndex: styles.indexOf(selected),
          itemCount: styles.length,
          minItemWidth: 48,
          maxColumns: 6,
          itemBuilder: (ctx, index) {
            final i = styles[index];
            return Semantics(
              label: names[i],
              child: GestureDetector(
                key: Key('card-style-$i'),
                behavior: HitTestBehavior.opaque,
                onTap: () => update(() {
                  d.style = i;
                  d.cardImage = '';
                }),
                child: Container(
                  height: 48,
                  decoration: BoxDecoration(
                    gradient: _plasticGradient(i),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: selected == i
                      ? Icon(
                          Icons.check_rounded,
                          size: 21,
                          color: _palePlastic(i)
                              ? const Color(0xff24354b)
                              : Colors.white,
                        )
                      : null,
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final credit = d.debit;
    final hasActivity = linked;
    final issuer = cardType || d.shownBank.isNotEmpty;
    final network = cardType || d.network != CardNetwork.none;
    final money = maskBalance
        ? '••••'
        : host.visibleCash(d.balance * (credit ? -1 : 1), d.currency);
    return _BillPage(
      [
        previewPass(),
        const SizedBox(height: 18),
        _BillBlock(
          [
            LayoutBuilder(
              builder: (context, box) {
                final wide =
                    box.maxWidth >= 272 &&
                    MediaQuery.textScalerOf(context).scale(15) <= 17;
                final name = inputBox(
                  d.name,
                  wide
                      ? '账户名称'
                      : credit
                      ? '信用卡名称'
                      : '账户名称',
                  (v) => update(() {
                    d.name = v;
                    if (!d.manual && d.old == null && d.shownBank.isEmpty) {
                      final matched = _issuerMatch(v);
                      d.icon = matched < (cardType ? 33 : 16) ? 33 : matched;
                    }
                  }),
                );
                if (!cardType && d.tail.isEmpty) {
                  return name;
                }
                final tail = inputBox(
                  d.tail,
                  wide ? '尾号选填' : '尾号（选填）',
                  (v) => update(() => d.tail = v),
                  number: true,
                );
                return wide
                    ? Row(
                        children: [
                          Expanded(child: name),
                          const SizedBox(width: 10),
                          SizedBox(
                            width: math.max(
                              106,
                              MediaQuery.textScalerOf(context).scale(14.6) * 4 +
                                  40,
                            ),
                            child: tail,
                          ),
                        ],
                      )
                    : Column(
                        children: [name, const SizedBox(height: 10), tail],
                      );
              },
            ),
            const SizedBox(height: 24),
            marker(context.english ? 'Type' : '类型'),
            const SizedBox(height: 14),
            typeChoices(),
            if (issuer || network) const SizedBox(height: 12),
            if (issuer) ...[
              field(
                context.english ? 'Bank' : '银行',
                d.shownBank.isNotEmpty
                    ? d.shownBank
                    : context.english
                    ? 'None'
                    : '不选',
                pickBank,
                key: const Key('card-bank'),
                mark: d.shownBank.isEmpty ? null : _BankLogo(d.shownBank, 25),
              ),
            ],
            if (network) ...[
              if (issuer) _rule(context),
              field(
                context.uiLabel('卡组织'),
                context.uiLabel(d.network.label),
                pickNetwork,
                key: const Key('card-network'),
              ),
            ],
          ],
          rules: false,
          padding: EdgeInsets.fromLTRB(16, 16, 16, issuer || network ? 6 : 18),
        ),
        const SizedBox(height: 18),
        _BillBlock(
          [
            if (hasActivity)
              field(
                context.english ? 'Currency' : '币种',
                d.currency,
                () => host.notice(
                  context.english
                      ? 'Currency locked by linked entries'
                      : '已关联流水或账单，币种不可更改',
                ),
                key: const Key('card-locked-currency'),
                locked: true,
              )
            else ...[
              marker(context.english ? 'Currency' : '币种'),
              const SizedBox(height: 14),
              currencyChoices(),
              const SizedBox(height: 21),
            ],
            _rule(context),
            switches(
              credit ? '跟踪欠款' : '跟踪余额',
              d.track,
              () => update(() => d.track = !d.track),
            ),
            if (d.track) ...[
              _rule(context),
              field(
                credit ? '当前欠款' : '当前余额',
                money,
                balance,
                key: const Key('card-balance'),
              ),
              _rule(context),
              switches(
                '算进净资产',
                d.included,
                () => update(() => d.included = !d.included),
              ),
              if (credit) ...[
                _rule(context),
                field(
                  '信用额度',
                  maskLimit
                      ? '••••'
                      : d.limit == 0
                      ? '不填'
                      : host.visibleCash(d.limit, d.currency),
                  () async {
                    hideKeys();
                    final n = await host._billAmount(
                      d.currency,
                      maskLimit ? 0 : d.limit,
                      requireInput: maskLimit,
                      label: '信用额度',
                      zero: true,
                    );
                    if (n != null) {
                      update(() {
                        d.limit = n;
                        d.enteredLimit = true;
                      });
                    }
                  },
                ),
                _rule(context),
                field('还款日', d.due == 0 ? '不填' : '每月 ${d.due} 日', () async {
                  hideKeys();
                  final n = await host.serviceSheet<int>(
                    (ctx) => Column(
                      children: [
                        host.serviceTitle('还款日'),
                        const SizedBox(height: 12),
                        LayoutBuilder(
                          builder: (ctx, box) {
                            final columns = (box.maxWidth / 48).floor().clamp(
                              1,
                              7,
                            );
                            return Wrap(
                              alignment: WrapAlignment.start,
                              children: [
                                for (int day = 1; day <= 31; day++)
                                  SizedBox(
                                    width: (box.maxWidth / columns)
                                        .floorToDouble(),
                                    child: _DateNumber(
                                      day,
                                      key: Key('card-due-$day'),
                                      selected: day == d.due,
                                      onPick: () => Navigator.pop(ctx, day),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 12),
                        _Button('不填', () => Navigator.pop(ctx, 0), fill: true),
                      ],
                    ),
                  );
                  if (n != null) update(() => d.due = n);
                }),
              ],
            ],
          ],
          rules: false,
          padding: EdgeInsets.fromLTRB(16, hasActivity ? 6 : 20, 16, 6),
        ),
        const SizedBox(height: 18),
        _BillBlock(
          [bankIcons(), const SizedBox(height: 22), finishes()],
          rules: false,
          padding: const EdgeInsets.all(16),
        ),
        const SizedBox(height: 19),
        if (d.old != null && !d.old!.archived)
          TextButton(
            onPressed: () async {
              d.leaving = true;
              await host.closeCard(d.old!, context);
              if (context.mounted &&
                  mounted &&
                  ModalRoute.of(context)?.isCurrent == true) {
                d.leaving = false;
              }
            },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  hasActivity
                      ? Icons.archive_outlined
                      : Icons.delete_outline_rounded,
                  color: context.accent,
                  size: 17,
                ),
                const SizedBox(width: 5),
                Text(
                  hasActivity ? '归档账户' : '删除账户',
                  style: type(14, color: context.accent),
                ),
              ],
            ),
          ),
      ],
      title: d.old == null ? '添加账户' : '编辑账户',
      save: save,
      saveKey: const Key('card-save'),
      error: error,
    );
  }
}
