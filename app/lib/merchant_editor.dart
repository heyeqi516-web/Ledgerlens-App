part of 'main.dart';

typedef _ShopEdit = ({String name, String? art, bool first, String? rule});

class _MerchantEditor extends StatefulWidget {
  const _MerchantEditor(
    this.owner,
    this.category,
    this.items,
    this.suggestions,
    this.original,
  );
  final _OverviewState owner;
  final Category category;
  final List<String> items, suggestions;
  final String? original;

  @override
  State<_MerchantEditor> createState() => _MerchantEditorState();
}

class _MerchantEditorState extends State<_MerchantEditor> {
  late final field = TextEditingController(text: widget.original);
  late final labels = _categoryNames(widget.owner.book, false);
  String? art, error, rule;
  Future<void> chooseRule() async {
    FocusScope.of(context).unfocus();
    final selected = await widget.owner.pickPostingCategory(
      rule ?? book.merchantRules[name] ?? '',
      rules: true,
    );
    if (mounted && selected != null) setState(() => rule = selected);
  }

  String get ruleLabel {
    final id = rule ?? book.merchantRules[name];
    if (id == MerchantMemory.off) return '不建议';
    if (id == MerchantMemory.ambiguous) return '按次选择';
    if (id == null || id.isEmpty) return '自动';
    return book.category(id)?.name ?? '自动';
  }

  String get name => field.text.trim();
  LedgerBook get book => widget.owner.book;
  bool get adding => widget.original == null;

  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  void save({bool first = false}) {
    final text = name;
    final problem = text.isEmpty
        ? '请输入名称'
        : labels.contains(text)
        ? '已有同名分类'
        : widget.items.any(
            (s) =>
                s != widget.original && s.toLowerCase() == text.toLowerCase(),
          )
        ? '已在常用商家中'
        : null;
    if (problem != null) {
      setState(() => error = problem);
      return;
    }
    Navigator.pop(context, (name: text, art: art, first: first, rule: rule));
  }

  Future<void> search() async {
    FocusScope.of(context).unfocus();
    final result = await widget.owner.getMark(query: name);
    if (mounted && result != null) setState(() => art = result);
  }

  void suggest(String text) {
    field.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(() => error = null);
  }

  // Preview only local artwork during input. Schedule network work after Save.
  Widget preview(BuildContext ctx) {
    final manual = art ?? resolvedMark(book, name);
    if (manual != null && manual.isNotEmpty) {
      return BrandTile.stored(manual, 49);
    }
    final b = widget.owner.brandStore?.shortcut(name) ?? brandForTitle(name);
    final bytes = b == null ? null : widget.owner.brandStore?.slot(b).value;
    if (bytes != null) return BrandTile(bytes, 49, brand: b);
    return _localBadge(
          ctx,
          b is DirectoryBrand ? name : b?.name ?? name,
          49,
          initial: b != null || !starterShopCategories.containsKey(name),
        ) ??
        _ReceiptEmblem(_shopLook(name, widget.category), size: 49);
  }

  @override
  Widget build(BuildContext context) {
    final suggestions = name.isEmpty
        ? widget.suggestions.take(6)
        : findBrands(name)
              .map((b) => b.name)
              .where(
                (s) =>
                    s != name &&
                    !widget.items.contains(s) &&
                    !labels.contains(s),
              )
              .take(4);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            GestureDetector(onTap: search, child: preview(context)),
            const SizedBox(width: 13),
            Expanded(
              child: TextField(
                key: const Key('merchant-name'),
                autocorrect: false,
                enableIMEPersonalizedLearning: false,
                hintLocales: context.writingLocales,
                controller: field,
                autofocus: adding,
                maxLength: 48,
                textInputAction: TextInputAction.done,
                onChanged: (_) => setState(() => error = null),
                onSubmitted: (_) => save(),
                style: type(17, color: context.text, weight: semibold),
                decoration: InputDecoration(
                  hintText: '商家名称',
                  errorText: error,
                  counterText: '',
                  filled: true,
                  fillColor: context.text.withValues(alpha: .055),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
          ],
        ),
        if (suggestions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(
              spacing: 7,
              runSpacing: 6,
              children: [
                for (final s in suggestions)
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: context.link,
                      backgroundColor: context.link.withValues(alpha: .075),
                      minimumSize: const Size(42, 36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () => suggest(s),
                    child: Text(s),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        _ServiceRow(
          '默认分类',
          chooseRule,
          value: ruleLabel,
          key: const Key('merchant-rule'),
        ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            TextButton.icon(
              key: const Key('merchant-art'),
              onPressed: search,
              icon: const Icon(Icons.image_search_rounded, size: 19),
              label: Text(context.uiLabel('选择图标')),
            ),
            if ((art ?? book.titleMarks[name] ?? '').isNotEmpty)
              TextButton(
                onPressed: () => setState(() => art = ''),
                child: const Text('恢复自动匹配'),
              ),
            if (!adding && widget.items.first != widget.original)
              TextButton.icon(
                onPressed: () => save(first: true),
                icon: const Icon(Icons.vertical_align_top_rounded, size: 18),
                label: const Text('移到最前'),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            if (!adding) ...[
              Expanded(
                child: _Button(
                  '移出常用',
                  () => Navigator.pop(context, (
                    name: '',
                    rule: null as String?,
                    art: null as String?,
                    first: false,
                  )),
                  danger: true,
                  fill: true,
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: _Button('保存', () => save(), primary: true, fill: true),
            ),
          ],
        ),
      ],
    );
  }
}
