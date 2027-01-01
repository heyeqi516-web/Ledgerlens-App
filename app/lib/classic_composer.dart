part of 'main.dart';

const _receiptPaper = Color(0xfff7f7fa);

class _ReceiptToggle extends StatelessWidget {
  const _ReceiptToggle(
    this.labels,
    this.index,
    this.select, {
    this.glass = false,
    this.reduce = false,
  });
  final List<String> labels;
  final int index;
  final ValueChanged<int> select;
  final bool glass, reduce;
  @override
  Widget build(BuildContext context) => _Segments(
    labels,
    index,
    (i) {
      if (i != index) select(i);
    },
    glass: glass,
    reduce: reduce,
    height: 50,
  );
}

class _ReceiptAccountIcon extends StatelessWidget {
  const _ReceiptAccountIcon(this.card, {this.size = 23});
  final Account? card;
  final double size;
  @override
  Widget build(BuildContext context) {
    final a = card;
    if (a != null) return _AccountEmblem(a, size);
    return Container(
      height: size,
      width: size,
      decoration: BoxDecoration(
        color: context.secondary,
        shape: BoxShape.circle,
      ),
      child: Icon(Icons.remove_rounded, size: size * .65, color: Colors.white),
    );
  }
}

extension _ClassicAccounts on _OverviewState {
  String classicBalance(Account a, {bool withLabel = false}) {
    if (!a.track) return '不计余额';
    final n = book.balance(a.id);
    final debt = a.type.debtLike && n < 0;
    return '${debt
        ? "欠 "
        : withLabel
        ? "余额 "
        : ""}${visibleCash(debt ? -n : n, a.unit)}';
  }

  Future<String?> classicAccounts(
    String? selected,
    List<Account> cards,
    String title,
    bool mandatory, {
    String? unit,
    String Function()? titleBuilder,
  }) => receiptPanel<String>((ctx) {
    Widget accountChoice(Account? a) => Semantics(
      button: true,
      selected: selected == (a?.id ?? ''),
      excludeSemantics: true,
      label: a == null
          ? '不绑定账户'
          : '${a.name}，${classicBalance(a, withLabel: true)}',
      onTap: () {
        if (ModalRoute.isCurrentOf(ctx) == true) {
          tick();
          Navigator.pop(ctx, a?.id ?? '');
        }
      },
      child: GestureDetector(
        key: ValueKey('choose-account-${a?.id ?? ""}'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (ModalRoute.isCurrentOf(ctx) != true) return;
          tick();
          Navigator.pop(ctx, a?.id ?? '');
        },
        child: Container(
          height: 56,
          margin: const EdgeInsets.symmetric(vertical: 3),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: selected == (a?.id ?? '')
                ? (ctx.dark ? const Color(0xff2d2d32) : const Color(0xfff0f0f3))
                : null,
            borderRadius: BorderRadius.circular(19),
          ),
          child: Row(
            children: [
              _ReceiptAccountIcon(a, size: 33),
              const SizedBox(width: 11),
              Expanded(
                child: fitText(
                  a?.name ?? '不绑定账户',
                  type(
                    16,
                    weight: selected == (a?.id ?? '') ? strong : semibold,
                    color: ctx.text,
                  ),
                  alignment: Alignment.centerLeft,
                ),
              ),
              if (a != null)
                Flexible(
                  child: fitText(
                    classicBalance(a),
                    type(14, color: ctx.secondary),
                    alignment: Alignment.centerRight,
                  ),
                ),
              const SizedBox(width: 8),
              Icon(
                selected == (a?.id ?? '') ? Icons.check_rounded : null,
                color: ctx.link,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(ctx).height * .786,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(left: 12, right: 12, bottom: 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const _ReceiptGrip(dismissible: true),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: fitText(
                titleBuilder?.call() ?? (title == '选择账户' ? '账户' : title),
                type(18, weight: strong, color: ctx.text),
              ),
            ),
            const SizedBox(height: 13),
            for (final a in cards) accountChoice(a),
            const SizedBox(height: 5),
            Semantics(
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () async {
                  if (ModalRoute.isCurrentOf(ctx) != true) return;
                  final a = await editAccount(initialCurrency: unit ?? 'CNY');
                  if (a != null &&
                      ctx.mounted &&
                      ModalRoute.isCurrentOf(ctx) == true) {
                    Navigator.pop(ctx, a.id);
                  }
                },
                child: SizedBox(
                  height: 52,
                  child: Row(
                    children: [
                      const SizedBox(width: 12),
                      CircleAvatar(
                        backgroundColor: ctx.text.withValues(alpha: .065),
                        radius: 16,
                        child: Icon(
                          Icons.add_rounded,
                          color: ctx.secondary,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        '添加账户',
                        style: type(16, color: ctx.secondary, weight: semibold),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (!mandatory) accountChoice(null),
          ],
        ),
      ),
    );
  });
}

extension _ClassicComposer on _ComposerState {
  int get previewValue =>
      units ??
      (amount.isEmpty
          ? 0
          : calculate(
                  amount.substring(0, amount.length - 1),
                  digits: places(this.unit),
                ) ??
                0);
  Duration speed(int ms) => Duration(milliseconds: owner.reduce ? 0 : ms);

  Future<void> removeOriginal() async {
    if (reviewing) return;
    final original = widget.original;
    if (original != null && book.hasRefunds(original)) {
      owner.notice('请先撤销退款');
      return;
    }
    if (original == null ||
        !await owner.confirmAction(
          '删除这笔记录？',
          original.title,
          action: '删除',
          danger: true,
        ) ||
        !mounted ||
        !owner.mounted) {
      return;
    }
    late Entries removed;
    owner.change(() => removed = book.withdraw(original));
    done = true;
    Navigator.pop(context);
    owner.notice(
      '记录已删除',
      undo: () => owner.change(() => book.reinstate(removed)),
    );
  }

  Future<void> amountEditor() async {
    final value = await owner.input(
      '金额',
      initial: masked ? '' : amount,
      protectAmount: true,
      numeric: true,
      max: 84,
      hint: '可输入加减算式',
      check: (v) => v.isEmpty || calculate(v, digits: places(this.unit)) != null
          ? null
          : '请检查金额和小数位',
    );
    if (value != null) {
      final expression = value
          .replaceAll(' ', '')
          .replaceAll('-', '−')
          .replaceAll('＋', '+');
      refresh(() => enterAmount(expression), field: _InputField.amount);
    }
  }

  Future<void> editNote() async {
    _noteFocus.unfocus();
    String value = note;
    var exclude = excludeBudget;
    final result = await owner.receiptPanel<String>(
      (ctx) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
        child: Column(
          children: [
            const _ReceiptGrip(),
            Text(
              '备注',
              style: type(18, weight: strong, color: ctx.text),
            ),
            const SizedBox(height: 16),
            TextFormField(
              initialValue: value,
              autofocus: true,
              autocorrect: false,
              enableSuggestions: true,
              hintLocales: ctx.writingLocales,
              enableIMEPersonalizedLearning: false,
              minLines: 1,
              maxLines: 5,
              maxLength: 500,
              onChanged: (v) => value = v,
              style: type(16, color: ctx.text, height: 1.35),
              decoration: _receiptFieldDecoration(ctx, '写点什么…'),
            ),
            if (flow == Flow.expense)
              StatefulBuilder(
                builder: (ctx, redraw) => _ServiceRow(
                  '不计入预算',
                  () => redraw(() => exclude = !exclude),
                  key: const Key('exclude-budget'),
                  on: exclude,
                  detail: '仍计入支出和账户余额',
                  icon: Icons.pie_chart_outline_rounded,
                ),
              ),
            const SizedBox(height: 8),
            _ReceiptAction('完成', () => Navigator.pop(ctx, value.trim())),
          ],
        ),
      ),
    );
    if (result != null && mounted) {
      refresh(() {
        excludeBudget = exclude;
        note = result;
        _noteInput.value = TextEditingValue(
          text: result,
          selection: TextSelection.collapsed(offset: result.length),
        );
      });
    }
  }

  bool get repayment =>
      transfer && book.card(target)?.type == AccountType.credit;
  (Color, IconData) get headerLook => transfer
      ? (const Color(0xff6b7896), Icons.swap_horiz_rounded)
      : title.isNotEmpty
      ? _shopLook(title, cat)
      : _receiptLook(cat);

  Widget _readout(WidgetBuilder build) => ListenableBuilder(
    listenable: _inputChanges,
    builder: (ctx, _) => build(ctx),
  );

  Widget _amountLine(BuildContext ctx) {
    if (recognition?.incomplete == true && amount.isEmpty && !transfer) {
      return Center(
        child: Text(
          '¥ —',
          style: type(34, weight: semibold, color: Colors.white),
        ),
      );
    }
    final value = previewValue;
    return Amount(
      value,
      size: 44,
      unit: this.unit,
      sign: value < 0 ? '−' : '',
      hidden: masked,
      color: Colors.white,
    );
  }

  Widget _statusLine(BuildContext _) {
    final message =
        error ??
        success ??
        (masked
            ? ''
            : amount.contains('+') ||
                  amount.contains('−') ||
                  amount.endsWith('.') ||
                  amount.contains('.') && amount.endsWith('0')
            ? amount.replaceAll('+', ' + ').replaceAll('−', ' − ')
            : plan
            ? '计划 · $cycleCaption'
            : widget.asTemplate
            ? '随手记'
            : recognition != null && amount.isEmpty && !transfer
            ? recognition!.candidates.isEmpty
                  ? '请填金额'
                  : '选择或输入金额'
            : recognition?.approximate == true &&
                  recognition?.clock == time &&
                  !transfer
            ? '约 $time'
            : '');
    return Semantics(
      liveRegion: error != null || success != null,
      child: GestureDetector(
        onTap: plan && !widget.asTemplate ? configure : null,
        child: fitText(
          context.uiLabel(message),
          type(
            14,
            color: error == null
                ? Colors.white.withValues(alpha: .9)
                : const Color(0xffffdbbe),
          ),
        ),
      ),
    );
  }

  Widget receiptHeader(double top, double head) {
    final look = headerLook, compact = head < 203;
    final label = _receiptLabel(cat);
    final showName = title.isNotEmpty && title != cat.name && title != label;
    final redTransfer =
        transfer && (book.card(source)?.style == 0 || repayment);
    final deep = redTransfer
        ? const Color(0xff8a3035)
        : transfer
        ? const Color(0xff365c9d)
        : mix(look.$1, Colors.black, .28);
    final dark = transfer
        ? const Color(0xff41191c)
        : flow == Flow.income
        ? const Color(0xff002c30)
        : switch (cat.id) {
            'coffee' => const Color(0xff132740),
            'train' => const Color(0xff401832),
            'food' => const Color(0xff09332f),
            _ => mix(const Color(0xff181828), look.$1, .125),
          };
    final icon = compact ? 34.0 : 44.0;
    return RepaintBoundary(
      child: ClipPath(
        clipper: const _Serif(),
        child: SizedBox(
          height: top + head,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (owner.studio)
                _StudioReceiptWash(
                  flow: flow,
                  color: look.$1,
                  reduce: owner.reduce,
                )
              else ...[
                AnimatedContainer(
                  duration: speed(320),
                  curve: Curves.easeOutCubic,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                      colors: [
                        redTransfer
                            ? const Color(0xff471521)
                            : mix(look.$1, dark, .32),
                        deep,
                        redTransfer
                            ? const Color(0xffae393c)
                            : transfer
                            ? const Color(0xff326abd)
                            : mix(look.$1, Colors.black, .08),
                      ],
                    ),
                  ),
                ),
                AnimatedContainer(
                  duration: speed(340),
                  curve: Curves.easeOutCubic,
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(-.68, -1.07),
                      radius: .885,
                      transform: const _ReceiptGradient(),
                      colors: [dark, dark, dark.withValues(alpha: 0)],
                      stops: const [0, .4, 1],
                    ),
                  ),
                ),
              ],
              Padding(
                padding: EdgeInsets.fromLTRB(16, top + 6, 16, 13),
                child: Column(
                  children: [
                    Row(
                      children: [
                        _CalendarControl(
                          '关闭',
                          () => Navigator.pop(context),
                          icon: Icons.close_rounded,
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 15),
                            child: _ReceiptToggle(
                              widget.asTemplate || reviewing
                                  ? [
                                      context.uiLabel('支出'),
                                      context.uiLabel('收入'),
                                    ]
                                  : [
                                      context.uiLabel('支出'),
                                      context.uiLabel('收入'),
                                      context.uiLabel('转账'),
                                    ],
                              transfer
                                  ? 2
                                  : flow == Flow.income
                                  ? 1
                                  : 0,
                              (i) {
                                pickFlow(i);
                              },
                              glass: true,
                              reduce: owner.reduce,
                            ),
                          ),
                        ),
                        if (widget.original != null && !reviewing)
                          _CalendarControl(
                            '删除',
                            removeOriginal,
                            icon: Icons.delete_outline_rounded,
                          )
                        else if (draftable)
                          ValueListenableBuilder<bool>(
                            valueListenable: _canDiscard,
                            builder: (ctx, available, _) => available
                                ? _CalendarControl(
                                    ctx.english ? 'Discard draft' : '丢弃草稿',
                                    discardCurrentDraft,
                                    key: const Key('entry-discard'),
                                    icon: Icons.delete_outline_rounded,
                                  )
                                : const SizedBox(width: 48),
                          )
                        else
                          const SizedBox(width: 48),
                      ],
                    ),
                    const Spacer(flex: 5),
                    Semantics(
                      button: true,
                      excludeSemantics: true,
                      onTap: transfer ? transferOptions : merchant,
                      label: transfer
                          ? repayment
                                ? '还信用卡，转账设置'
                                : '转账设置'
                          : [
                              label,
                              if (showName) title,
                              flow == Flow.income ? '收入名称' : '选在哪花的',
                            ].join('，'),
                      child: GestureDetector(
                        key: const Key('merchant'),
                        behavior: HitTestBehavior.opaque,
                        onTap: transfer ? transferOptions : merchant,
                        child: _TapArea(
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AnimatedSwitcher(
                                duration: speed(200),
                                switchInCurve: Curves.easeOutCubic,
                                switchOutCurve: Curves.easeInCubic,
                                transitionBuilder: (child, a) => FadeTransition(
                                  opacity: a,
                                  child: ScaleTransition(
                                    scale: Tween(
                                      begin: .83,
                                      end: 1.0,
                                    ).animate(a),
                                    child: child,
                                  ),
                                ),
                                child: transfer
                                    ? _ReceiptEmblem(
                                        look,
                                        size: icon,
                                        key: ValueKey(look),
                                      )
                                    : _artwork(
                                        context,
                                        book,
                                        title,
                                        icon,
                                        _ReceiptEmblem(
                                          look,
                                          size: icon,
                                          key: ValueKey(look),
                                        ),
                                        category: cat,
                                      ),
                              ),
                              SizedBox(height: compact ? 3 : 7),
                              SizedBox(
                                height: 18,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text.rich(
                                    TextSpan(
                                      style: type(
                                        15,
                                        color: Colors.white,
                                        weight: semibold,
                                      ),
                                      children: [
                                        TextSpan(
                                          text: repayment
                                              ? '还信用卡'
                                              : transfer
                                              ? '转账'
                                              : label,
                                        ),
                                        if (owner.studio && transfer)
                                          TextSpan(
                                            text: '  ·  转账设置',
                                            style: type(
                                              14,
                                              color: Colors.white.withValues(
                                                alpha: .78,
                                              ),
                                            ),
                                          ),
                                        if (!transfer && showName)
                                          TextSpan(text: '  ·  $title'),
                                        if (!transfer &&
                                            !showName &&
                                            flow == Flow.expense)
                                          TextSpan(
                                            text: owner.studio
                                                ? '  ·  选择商户'
                                                : '  ·  在哪花的',
                                            style: type(
                                              14,
                                              color: Colors.white.withValues(
                                                alpha: .7,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const Spacer(flex: 2),
                    SizedBox(
                      height: compact ? 37 : 49,
                      width: double.infinity,
                      child: GestureDetector(
                        onLongPress: amountEditor,
                        behavior: HitTestBehavior.opaque,
                        child: Stack(
                          alignment: Alignment.center,
                          fit: StackFit.expand,
                          children: [
                            RepaintBoundary(
                              child: _readout((ctx) {
                                final retry =
                                    spoken &&
                                    replaceAmount &&
                                    amount.isNotEmpty;
                                final mic =
                                    draftable &&
                                    !transfer &&
                                    !plan &&
                                    (widget.template == null ||
                                        spoken ||
                                        recognition != null) &&
                                    (amount.isEmpty || retry);
                                if (!mic) return _amountLine(ctx);
                                return Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 44,
                                      ),
                                      child: _amountLine(ctx),
                                    ),
                                    if (amount.isEmpty)
                                      Align(
                                        alignment: Alignment.centerLeft,
                                        child: IconButton(
                                          key: const Key('entry-screenshot'),
                                          tooltip: context.uiLabel('图片识别'),
                                          onPressed: photoEntry,
                                          icon: const Icon(
                                            Icons.image_search_rounded,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: _PressToSpeak(
                                        owner: owner,
                                        onText: (text) =>
                                            dictateEntry(transcript: text),
                                        child: IconButton(
                                          tooltip: retry ? '重新说' : '语音记账',
                                          key: const Key('entry-voice'),
                                          onPressed: dictateEntry,
                                          icon: Icon(
                                            Icons.mic_none_rounded,
                                            semanticLabel: retry
                                                ? '重新说'
                                                : '语音记账',
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                );
                              }),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const Spacer(flex: 2),
                    SizedBox(
                      height: 17,
                      child: RepaintBoundary(child: _readout(_statusLine)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget receiptCategories() {
    final list = _receiptCategories(book, flow == Flow.income);
    Future<void> manage(Category? c) async {
      if (c == null) {
        await owner.classicManageCategories(income: flow == Flow.income);
      } else {
        await owner.changeCategory(c);
      }
      if (!mounted) return;
      refresh(() {
        if (cat.hidden || book.category(cat.parent)?.hidden == true) {
          cat = options.firstOrNull ?? cat;
        }
      });
    }

    final body = owner.studio
        ? context.sheet
        : context.dark
        ? const Color(0xff121215)
        : _receiptPaper;

    final groups = <String, List<Category>>{};
    for (final c in book.categories) {
      if (!c.hidden &&
          c.parent.isNotEmpty &&
          c.income == (flow == Flow.income)) {
        (groups[c.parent] ??= []).add(c);
      }
    }
    // Merchant and subcategory are two independent fields. A meal can
    // be both lunch and a named restaurant without adding a category per shop.
    final menus = flow == Flow.expense
        ? _shopMenus(book)
        : <String, List<String>>{};
    Future<void> customize() async {
      await owner.merchantShortcuts(category: expandedCategory);
      if (!mounted) return;
      refresh(() {});
    }

    bool expands(String id) =>
        groups.containsKey(id) ||
        menus.containsKey(id) ||
        (flow == Flow.expense && book.shops.customized(id));
    final current = list.indexWhere((c) => c.id == expandedCategory);
    final children = groups[expandedCategory] ?? const <Category>[];
    final shops = menus[expandedCategory] ?? const <String>[];
    void bringIntoView() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final anchor = childPanel.currentContext;
        if (!mounted || anchor == null) return;
        Scrollable.ensureVisible(
          anchor,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          duration: speed(210),
          curve: Curves.easeOutCubic,
        );
      });
    }

    Widget merchantCell(BuildContext ctx, String name) {
      final active = title == name;
      final fallback = _ReceiptEmblem(_shopLook(name, cat), size: 36);
      return Semantics(
        button: true,
        selected: active,
        label: name,
        excludeSemantics: true,
        child: GestureDetector(
          key: ValueKey('shortcut-$name'),
          onLongPress: customize,
          behavior: HitTestBehavior.opaque,
          onTap: () {
            owner.tick();
            refresh(() {
              title = active ? '' : name;
              pickedShop = active ? null : name;
              if (!active && book.merchantRules.containsKey(name)) {
                final preferred = book.suggestMerchant(name);
                if (preferred != null) cat = preferred;
              }
            });
          },
          child: Column(
            children: [
              AnimatedContainer(
                duration: speed(150),
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    width: 1.6,
                    color: active ? ctx.link : Colors.transparent,
                  ),
                ),
                child: _artwork(ctx, book, name, 36, fallback, category: cat),
              ),
              const SizedBox(height: 3),
              SizedBox(
                height: 17,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: fitText(
                    name,
                    type(
                      12,
                      weight: active ? strong : semibold,
                      color: active ? ctx.link : ctx.text,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    void choose(Category? c) {
      if (c == null) {
        manage(null);
        return;
      }
      owner.tick();
      refresh(() {
        if (c.parent.isNotEmpty) {
          cat = cat.id == c.id ? book.category(c.parent)! : c;
        } else {
          expandedCategory = expandedCategory == c.id || !expands(c.id)
              ? null
              : c.id;
          if (pickedShop != null &&
              !((menus[c.id] ?? []).contains(pickedShop))) {
            title = '';
            pickedShop = null;
          }
          cat = c;
        }
      });
      if (c.parent.isEmpty && expandedCategory != null) bringIntoView();
    }

    Widget rail(BuildContext ctx) {
      return LayoutBuilder(
        key: childPanel,
        builder: (ctx, box) => Column(
          children: [
            if (flow == Flow.expense)
              SizedBox(
                height: 70,
                child: Row(
                  children: [
                    Expanded(
                      child: shops.isEmpty
                          ? TextButton(
                              onPressed: customize,
                              child: const Text('添加常用商家'),
                            )
                          : ListView.builder(
                              key: ValueKey('shops-$expandedCategory'),
                              scrollDirection: Axis.horizontal,
                              itemExtent:
                                  (box.maxWidth - 47) / _categoryColumns,
                              itemCount: shops.length,
                              itemBuilder: (ctx, i) =>
                                  merchantCell(ctx, shops[i]),
                            ),
                    ),
                    SizedBox(
                      width: 47,
                      child: InkWell(
                        key: const Key('customize-shops'),
                        onTap: customize,
                        borderRadius: BorderRadius.circular(14),
                        child: Column(
                          children: [
                            SizedBox(
                              height: 45,
                              child: Icon(
                                Icons.tune_rounded,
                                color: ctx.link,
                                size: 21,
                              ),
                            ),
                            fitText('管理', type(12, color: ctx.link)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (children.isNotEmpty)
              SizedBox(
                height: 38,
                child: ListView.separated(
                  key: ValueKey('subcats-$expandedCategory'),
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  separatorBuilder: (_, _) => const SizedBox(width: 5),
                  itemCount: children.length,
                  itemBuilder: (ctx, i) {
                    final sub = children[i];
                    final active = cat.id == sub.id;
                    return Semantics(
                      button: true,
                      selected: active,
                      child: GestureDetector(
                        key: ValueKey('cat-${sub.id}'),
                        behavior: HitTestBehavior.opaque,
                        onLongPress: () => manage(sub),
                        onTap: () => choose(sub),
                        child: AnimatedContainer(
                          duration: speed(160),
                          margin: const EdgeInsets.symmetric(vertical: 2),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: active ? ctx.link : ctx.surface,
                            borderRadius: BorderRadius.circular(13),
                          ),
                          child: Row(
                            children: [
                              _categoryArt(sub, 17) ??
                                  Icon(
                                    _receiptLook(sub).$2,
                                    size: 15,
                                    color: active
                                        ? Colors.white
                                        : ctx.secondary,
                                  ),
                              const SizedBox(width: 4),
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 96),
                                child: fitText(
                                  sub.name,
                                  type(
                                    12.5,
                                    color: active ? Colors.white : ctx.text,
                                    weight: semibold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      );
    }

    Widget cell(BuildContext ctx, Category? c, {bool child = false}) {
      final size = math.min(
        50.0,
        (MediaQuery.sizeOf(ctx).width - 34) / _categoryColumns - 6,
      );
      final selected = c != null && (cat.id == c.id || cat.parent == c.id);
      return Semantics(
        button: true,
        selected: selected,
        child: GestureDetector(
          key: ValueKey('cat-${c?.id ?? "manage"}'),
          behavior: HitTestBehavior.opaque,
          onTap: () => choose(c),
          onLongPress: c == null ? null : () => manage(c),
          child: Column(
            children: [
              if (c != null)
                AnimatedScale(
                  scale: selected ? 1 : .995,
                  duration: speed(160),
                  curve: Curves.easeOutBack,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      if (_categoryArt(c, size) case final photo?)
                        DecoratedBox(
                          position: DecorationPosition.foreground,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(size * .24),
                            border: selected
                                ? Border.all(color: ctx.link, width: 2)
                                : null,
                          ),
                          child: photo,
                        )
                      else
                        _ReceiptEmblem(
                          _receiptLook(c),
                          size: size,
                          selected: selected,
                          frame: false,
                        ),
                      if (expands(c.id))
                        Positioned(
                          right: -2,
                          bottom: -1,
                          child: CircleAvatar(
                            radius: 8,
                            backgroundColor: selected
                                ? _receiptLook(c).$1
                                : ctx.dark
                                ? const Color(0xff63646d)
                                : ctx.secondary,
                            child: Icon(
                              expandedCategory == c.id
                                  ? Icons.expand_less
                                  : Icons.more_horiz,
                              size: 14,
                              color: Colors.white,
                            ),
                          ),
                        ),
                    ],
                  ),
                )
              else
                Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    border: Border.all(color: ctx.text.withValues(alpha: .15)),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(
                    Icons.tune_rounded,
                    size: 23,
                    color: ctx.secondary,
                  ),
                ),
              const SizedBox(height: 7),
              SizedBox(
                height: 17,
                child: fitText(
                  c == null
                      ? '管理'
                      : child
                      ? c.name
                      : _receiptLabel(c),
                  type(
                    13,
                    color: selected ? ctx.text : ctx.secondary,
                    weight: selected ? strong : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Stack(
      children: [
        ListView.builder(
          key: PageStorageKey('category-${flow.name}'),
          padding: const EdgeInsets.fromLTRB(15, 11, 19, 16),
          primary: false,
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          itemCount: list.length ~/ _categoryColumns + 1,
          itemBuilder: (ctx, row) {
            final expanded =
                current >= 0 &&
                current ~/ _categoryColumns == row &&
                expands(list[current].id);
            return Column(
              children: [
                SizedBox(
                  height: 82,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (
                        int i = row * _categoryColumns;
                        i < (row + 1) * _categoryColumns;
                        i++
                      )
                        Expanded(
                          child: i > list.length
                              ? const SizedBox.shrink()
                              : cell(ctx, list.elementAtOrNull(i)),
                        ),
                    ],
                  ),
                ),
                AnimatedSize(
                  duration: speed(205),
                  onEnd: expanded ? bringIntoView : null,
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: !expanded
                      ? const SizedBox(width: double.infinity)
                      : Container(
                          key: ValueKey('children-$expandedCategory'),
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: ctx.text.withValues(alpha: .052),
                            borderRadius: BorderRadius.circular(21),
                          ),
                          child: rail(ctx),
                        ),
                ),
              ],
            );
          },
        ),
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          height: 15,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [body.withValues(alpha: 0), body],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> transferFee() async {
    final value = await owner.amountPanel(
      '转账手续费',
      unit: this.unit,
      initial: fee > 0 ? fee : null,
      clear: fee > 0,
      clearText: '不计费用',
      note: '从转出账户另计支出',
    );
    if (value != null) refresh(() => fee = value);
  }

  Future<void> receiptValue() async {
    final n = await owner.amountPanel(
      '实际到账',
      unit: into,
      initial: parseUnits(received, places(into)),
      clear: true,
      clearText: '按当前报价换算',
    );
    if (n != null) {
      refresh(() {
        _dealRate = null;
        _fixedReceipt = owner.studio && n != 0;
        received = n == 0 ? '' : rawUnits(n, places(into));
        _storedPair = _restoredAmount && amount.isNotEmpty;
      });
    }
  }

  String get arrivedLabel {
    final n = arrival(units ?? 0);
    return n == null ? '需填写' : owner.visibleCash(n, into);
  }

  Future<void> transferOptions() async {
    if (plan && fee == 0 && !exchange) return configure();
    await owner.panel(
      '转账设置',
      (ctx) => StatefulBuilder(
        builder: (ctx, mount) {
          Future<void> edit(Future<void> Function() fn) async {
            await fn();
            if (ctx.mounted) mount(() {});
          }

          return Column(
            children: [
              _Section([
                if (!plan || fee > 0)
                  _Option(
                    '转账手续费',
                    () => edit(transferFee),
                    value: fee > 0 ? owner.visibleCash(fee, this.unit) : '无',
                  ),
                if (owner.studio && exchange)
                  _Option('成交价', () => edit(exchangePrice), value: rateCaption),
                if (exchange)
                  _Option(
                    '实际到账',
                    () => edit(receiptValue),
                    value: arrivedLabel,
                  ),
              ]),
              _Button(
                '完成',
                () => Navigator.pop(ctx),
                primary: true,
                fill: true,
              ),
            ],
          );
        },
      ),
    );
  }

  void swapAccounts() {
    if (source == target) return;
    owner.tick();
    final outgoing = units;
    final incoming = arrival(outgoing ?? 0);
    if (exchange &&
        (amount.isNotEmpty || received.isNotEmpty) &&
        (outgoing == null || outgoing <= 0)) {
      fail('请先检查转出金额');
      return;
    }
    if (exchange &&
        (outgoing ?? 0) > 0 &&
        (incoming == null || incoming <= 0)) {
      fail('请先填写实际到账再交换账户');
      return;
    }
    refresh(() {
      final originalSource = source;
      _fixedReceipt = false;
      source = target;
      target = originalSource;
      final outgoingFee = fee;
      fee = _reverseFee;
      _reverseFee = outgoingFee;
      // The two amounts are a pair. Re-quoting one side after reversal
      // would lose a manually specified price or introduce rounding drift.
      if (exchange) {
        // Retyping an outgoing amount may leave a manually agreed receipt.
        // Keep the pair private on reversal regardless of whether it matched.
        _storedPair =
            _storedPair ||
            _dealRate != null ||
            _restoredAmount && amount.isNotEmpty;
        _restoredAmount = _storedPair;
        amount = (incoming ?? 0) > 0
            ? rawUnits(incoming!, places(this.unit))
            : '';
        received = (outgoing ?? 0) > 0 ? rawUnits(outgoing!, places(into)) : '';
      } else {
        received = '';
      }
    });
  }

  Widget receiptTransfers() {
    Widget side(bool dest) {
      final id = dest ? target : source;
      final a = book.card(id);
      final body = a == null ? '请选择' : owner.classicBalance(a, withLabel: true);
      return Expanded(
        child: Semantics(
          button: true,
          label: dest ? '转入账户' : '转出账户',
          child: GestureDetector(
            key: Key(dest ? 'into' : 'from'),
            onTap: () => pickAccount(dest),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              height: 92,
              decoration: BoxDecoration(
                color: context.surface,
                borderRadius: BorderRadius.circular(22),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  SizedBox(
                    height: 16,
                    child: fitText(
                      dest ? '到' : '从',
                      type(12.5, color: context.secondary),
                    ),
                  ),
                  Row(
                    children: [
                      _ReceiptAccountIcon(a, size: 24),
                      const SizedBox(width: 8),
                      Flexible(
                        child: fitText(
                          a?.name ?? '选择账户',
                          type(16.5, color: context.text, weight: strong),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(
                    height: 16,
                    child: fitText(body, type(12.6, color: context.secondary)),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: Column(
        children: [
          Row(
            children: [
              side(false),
              SizedBox(
                width: 40,
                child: ActionIcon(
                  Icons.arrow_forward_rounded,
                  '交换账户',
                  swapAccounts,
                  key: const Key('transfer-direction'),
                  spokenLabel: '交换账户，长按展开转账设置',
                  hold: owner.studio && exchange
                      ? transferOptions
                      : toggleTransferDetails,
                  fg: context.secondary,
                ),
              ),
              side(true),
            ],
          ),
          _readout((_) {
            if (owner.studio && exchange) return exchangeLine();
            // In the ordinary flow the account pair stands alone. The
            // heading still opens transfer settings. Never hide a fee, an
            // agreed receipt or a missing price behind a hidden gesture.
            final needsPrice =
                exchange &&
                (units ?? 0) > 0 &&
                received.isEmpty &&
                (book.convert(units!, this.unit, into) ?? 0) <= 0;
            if (!_transferDetails &&
                fee <= 0 &&
                received.isEmpty &&
                !needsPrice) {
              return const SizedBox.shrink();
            }
            return Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 9,
                runSpacing: 6,
                children: [
                  if (!plan || fee > 0)
                    _Button(
                      fee > 0
                          ? '手续费 ${owner.visibleCash(fee, this.unit)}'
                          : '转账手续费',
                      transferFee,
                      small: true,
                    ),
                  if (exchange)
                    _Button('实际到账 $arrivedLabel', receiptValue, small: true),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget inlineNote(BuildContext ctx, {required bool typing}) => Container(
    height: 48,
    decoration: BoxDecoration(
      color: ctx.surface,
      borderRadius: BorderRadius.circular(22),
    ),
    child: Row(
      children: [
        Expanded(
          child: ValueListenableBuilder<TextEditingValue>(
            valueListenable: _noteInput,
            builder: (_, value, child) => Semantics(
              label: value.text.isEmpty ? null : '备注',
              child: child,
            ),
            child: TextFormField(
              key: const Key('entry-note'),
              controller: _noteInput,
              focusNode: _noteFocus,
              // Non-dense InputDecorator already adds the touch inset.
              // Center would offset the hint by that inset a second time.
              textAlignVertical: TextAlignVertical.top,
              autocorrect: false,
              enableSuggestions: true,
              hintLocales: ctx.writingLocales,
              enableIMEPersonalizedLearning: false,
              textInputAction: TextInputAction.done,
              maxLength: 500,
              maxLines: 1,
              onChanged: (value) =>
                  refresh(() => note = value, field: _InputField.note),
              style: type(14.5, weight: semibold, color: ctx.text),
              decoration: InputDecoration(
                isDense: false,
                counterText: '',
                border: InputBorder.none,
                constraints: const BoxConstraints.tightFor(height: 48),
                hintText: context.uiLabel('备注'),
                hintStyle: type(14.5, color: ctx.secondary),
                contentPadding: EdgeInsets.only(left: typing ? 14 : 10),
              ),
            ),
          ),
        ),
        Semantics(
          button: true,
          label: '展开备注',
          child: GestureDetector(
            key: const Key('entry-note-expand'),
            behavior: HitTestBehavior.opaque,
            onTap: editNote,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Icon(
                excludeBudget && flow == Flow.expense
                    ? Icons.pie_chart_outline_rounded
                    : Icons.more_horiz_rounded,
                size: 19,
                color: ctx.secondary,
              ),
            ),
          ),
        ),
        if (typing)
          IconButton(
            key: const Key('entry-note-collapse'),
            tooltip: ctx.english ? 'Close keyboard' : '收起键盘',
            onPressed: () => _noteFocus.unfocus(),
            color: ctx.link,
            icon: const Icon(Icons.keyboard_hide_outlined, size: 21),
          ),
      ],
    ),
  );

  Widget receiptActions() {
    final narrow = MediaQuery.sizeOf(context).width < 370;
    final a = book.card(source);
    Widget pill(
      String id,
      String value,
      VoidCallback tap, {
      Widget? glyph,
      VoidCallback? hold,
    }) {
      return Semantics(
        button: true,
        label: id == 'account'
            ? '账户，$value'
            : '日期，$value，${plan ? cycleCaption : "不重复"}',
        hint: hold == null ? null : '长按设置日期与周期',
        excludeSemantics: true,
        onTap: tap,
        onLongPress: hold,
        child: GestureDetector(
          key: Key('entry-$id'),
          onTap: tap,
          onLongPress: hold,
          behavior: HitTestBehavior.opaque,
          child: Container(
            height: 48,
            padding: EdgeInsets.symmetric(horizontal: narrow ? 7 : 10),
            decoration: BoxDecoration(
              color: context.surface,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Row(
              children: [
                if (glyph != null) ...[glyph, SizedBox(width: narrow ? 4 : 6)],
                Expanded(
                  child: fitText(
                    value,
                    type(14.5, color: context.text, weight: semibold),
                    alignment: glyph == null
                        ? Alignment.centerLeft
                        : Alignment.center,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 3, 14, 6),
      // Retain the field and selection while the keyboard takes focus.
      child: ListenableBuilder(
        listenable: _noteFocus,
        builder: (ctx, _) {
          final typing = _noteFocus.hasFocus;
          return Row(
            children: [
              if (!typing && !transfer) ...[
                Expanded(
                  flex: 10,
                  child: pill(
                    'account',
                    sourceName,
                    () => pickAccount(false),
                    glyph: a == null ? null : _ReceiptAccountIcon(a, size: 20),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              if (!typing && !widget.asTemplate) ...[
                Expanded(
                  flex: day.abs() > 1 && !narrow ? 14 : 11,
                  child: pill(
                    'date',
                    '${dayName(day)} $time',
                    editTime,
                    hold: reviewing ? null : configure,
                    glyph: narrow && !plan && !transfer
                        ? null
                        : Icon(
                            plan
                                ? Icons.event_repeat_rounded
                                : Icons.calendar_today_outlined,
                            size: 16,
                            color: plan ? context.link : context.secondary,
                          ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                key: const Key('entry-note-area'),
                flex: transfer ? 21 : 12,
                child: inlineNote(ctx, typing: typing),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget classicEntry(BuildContext context) {
    final top = math.max(28.0, MediaQuery.paddingOf(owner.context).top),
        bottom = MediaQuery.viewPaddingOf(context).bottom;
    final active = canPostAnother;
    final future =
        owner.studio &&
        day > 0 &&
        !widget.plan &&
        !widget.asTemplate &&
        widget.original == null;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: LayoutBuilder(
        builder: (ctx, box) {
          final usable = math.max(
            future ? 602.0 : 551.0,
            box.maxHeight - top - bottom,
          );
          final head = (usable * .316).clamp(178.0, 234.0);
          final keys = (usable * .306).clamp(173.0, 247.0);
          return Material(
            color: owner.studio
                ? ctx.sheet
                : ctx.dark
                ? const Color(0xff121215)
                : _receiptPaper,
            child: _ComposerInset(
              child: SingleChildScrollView(
                child: SizedBox(
                  height: usable + top + bottom,
                  child: Column(
                    children: [
                      receiptHeader(top, head),
                      if (recognition != null && !transfer && !plan)
                        _readout((ctx) => intakeActions(ctx)),
                      if (future)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
                          child: _Segments(
                            const ['记为计划', '立即入账'],
                            plan ? 0 : 1,
                            (i) {
                              if (plan == (i == 0)) return;
                              owner.tick();
                              refresh(() => plan = i == 0);
                            },
                            key: const Key('g-post-when'),
                            height: 39,
                            reduce: owner.reduce,
                          ),
                        ),
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: speed(178),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          child: KeyedSubtree(
                            key: ValueKey(flow),
                            child: transfer
                                ? Align(
                                    alignment: Alignment.topCenter,
                                    child: receiptTransfers(),
                                  )
                                : receiptCategories(),
                          ),
                        ),
                      ),
                      receiptActions(),
                      Padding(
                        padding: EdgeInsets.fromLTRB(10, 0, 10, bottom + 8),
                        child: _MoneyKeys(
                          height: keys,
                          reduce: owner.reduce,
                          press: (k) {
                            if (_noteFocus.hasFocus) _noteFocus.unfocus();
                            key(k);
                          },
                          accept: busy
                              ? null
                              : () {
                                  // A physical keyboard may leave the calculator visible.
                                  // Finish the note first, as with the keyboard's Done.
                                  if (_noteFocus.hasFocus) {
                                    _noteFocus.unfocus();
                                    return;
                                  }
                                  submit(false);
                                },
                          label: context.uiLabel(
                            widget.asTemplate
                                ? '保存'
                                : plan
                                ? '保存计划'
                                : future
                                ? '确认入账'
                                : '完成',
                          ),
                          again: active
                              ? () {
                                  _noteFocus.unfocus();
                                  submit(true);
                                }
                              : null,
                          wideFinish: !active,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

// The keyboard reports a new edge on each animation frame. Keep that
// dependency off the category grid, keycaps and receipt header.
class _ComposerInset extends StatelessWidget {
  const _ComposerInset({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: child,
  );
}

// Expand the dark corner of the header in proportion to its width.
class _ReceiptGradient extends GradientTransform {
  const _ReceiptGradient();
  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) =>
      Matrix4.diagonal3Values(bounds.width / bounds.height, 1, 1);
}

// A single gradient keeps the price legible under bright category icons.
// Only its outer stop picks up the color of the selected merchant.
class _StudioReceiptWash extends StatelessWidget {
  const _StudioReceiptWash({
    required this.flow,
    required this.color,
    required this.reduce,
  });
  final Flow flow;
  final Color color;
  final bool reduce;

  @override
  Widget build(BuildContext context) {
    final (top, bottom) = switch (flow) {
      Flow.income => (const Color(0xff173d4f), const Color(0xff167c74)),
      Flow.transfer => (const Color(0xff1a335a), const Color(0xff435e9d)),
      _ => (const Color(0xff133960), const Color(0xff1c69b8)),
    };
    final shade = context.dark ? .24 : 0.0;
    return AnimatedContainer(
      duration: Duration(milliseconds: reduce ? 0 : 255),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: const Alignment(-.9, -1),
          end: const Alignment(.72, 1),
          colors: [
            mix(top, Colors.black, shade),
            mix(mix(top, bottom, .68), Colors.black, shade),
            mix(mix(bottom, color, .17), Colors.black, shade),
          ],
          stops: const [0, .65, 1],
        ),
      ),
    );
  }
}
