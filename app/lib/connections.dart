part of 'main.dart';

const appVersion = String.fromEnvironment(
  'LEDGER_VERSION',
  defaultValue: '1.1.6',
);
const projectRepo = projectReleaseRepo;
const projectSource = bool.hasEnvironment('LEDGER_VERSION')
    ? 'https://github.com/$projectRepo'
    : 'https://github.com/$projectRepo/tree/v$appVersion';
// Foreground refreshes can complete while a modal rate page is still open.
final _priceObservers = Expando<Set<VoidCallback>>();
final _pendingPriceWrites = Expando<LedgerBook>();

String briefDate(String? iso) {
  final d = DateTime.tryParse(iso ?? '')?.toLocal();
  if (d == null) return '尚未更新';
  final hours = DateTime.now().difference(d).inHours;
  return '${shortDate(d)} ${two(d.hour)}:${two(d.minute)}${hours >= 48 ? ' · 较早' : ''}';
}

Future<T?> accessKey<T>(String scope, String action, [String? value]) async {
  try {
    return await device.invokeMethod<T>('serviceToken', {
      'scope': scope,
      'operation': action,
      'value': ?value,
    });
  } catch (_) {
    throw const ServiceFailure('设备密钥库不可用');
  }
}

extension _Connect on _OverviewState {
  void setPreference(String name, dynamic value) {
    if (!mounted) return;
    change(() => prefs[name] = value);
    unawaited(persist(settingsOnly: true));
  }

  Future<void> sourcePage(String url) async {
    try {
      final ok = await device.invokeMethod<bool>('source', url);
      if (ok != true) notice('没有能打开此链接的应用');
    } catch (_) {
      notice('不能打开链接');
    }
  }

  Widget sources() => Wrap(
    alignment: WrapAlignment.center,
    runSpacing: 4,
    spacing: 5,
    children: [
      for (final (title, url) in const [
        ('ExchangeRate-API', 'https://www.exchangerate-api.com/'),
        ('CoinGecko', 'https://www.coingecko.com/'),
      ])
        TextButton(
          onPressed: () => sourcePage(url),
          child: Text(
            '$title ↗',
            style: type(12.5, color: context.secondary, weight: semibold),
          ),
        ),
    ],
  );

  Future<bool> allow(Online s) async {
    if (online.enabled(s)) return true;
    final answer = await confirmAction(
      '允许${s.label}联网？',
      '${s.origin} · ${s.disclosure}',
      action: '允许',
    );
    if (!mounted || !answer) return false;
    change(() => online.setAllowed(s, true));
    unawaited(persist(settingsOnly: true));
    return true;
  }

  Future<void> onlinePage() async {
    if (classic) return classicNetwork();
    await panel(
      '联网',
      (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          void update() {
            if (ctx.mounted) refresh(() {});
          }

          Future<void> toggle(Online s) async {
            if (online.enabled(s)) {
              change(() => online.setAllowed(s, false));
              unawaited(persist(settingsOnly: true));
            } else {
              await allow(s);
            }
            update();
          }

          bool active(Online s) => online.enabled(s);
          return Column(
            children: [
              _Section([
                _Option(
                  '法币汇率',
                  () => toggle(Online.fiat),
                  flag: active(Online.fiat),
                  icon: Icons.currency_exchange_rounded,
                ),
                _Option(
                  '数字资产报价',
                  () => toggle(Online.coins),
                  flag: active(Online.coins),
                  icon: Icons.toll_outlined,
                ),
                if (active(Online.fiat) || active(Online.coins))
                  _Option(
                    '自动更新报价',
                    () {
                      setPreference('ratesAuto', prefs['ratesAuto'] != true);
                      update();
                    },
                    flag: prefs['ratesAuto'] == true,
                    icon: Icons.sync_rounded,
                  ),
              ], note: '打开应用时更新，外币账单到期时补查。'),
              _Section([
                _Option(
                  '在线助手',
                  () => toggle(Online.chat),
                  flag: active(Online.chat),
                  icon: Icons.smart_toy_outlined,
                ),
                _Option(
                  '版本检查',
                  () => toggle(Online.updates),
                  flag: active(Online.updates),
                  icon: Icons.system_update_outlined,
                ),
              ], note: '联网功能可以分别关闭。不会发送整个账本。'),
              if (Online.values.any(active))
                _Button(
                  '关闭全部联网功能',
                  () {
                    change(() {
                      for (final s in Online.values) {
                        online.setAllowed(s, false);
                      }
                    });
                    unawaited(persist(settingsOnly: true));
                    update();
                  },
                  danger: true,
                  fill: true,
                ),
              const SizedBox(height: 12),
              _Section([
                _NetworkSpeechPack(this),
                _Option('汇率与币价', () async {
                  await ratesPage();
                  update();
                }),
                _Option('助手服务商', () async {
                  await assistantSettings();
                  update();
                }),
                _Option('版本与来源', () async {
                  await aboutPage();
                  update();
                }),
              ]),
            ],
          );
        },
      ),
    );
  }

  Future<void> configureToken(String scope, String title) async {
    bool present;
    try {
      present = await accessKey<bool>(scope, 'exists') == true;
    } on ServiceFailure catch (e) {
      notice(e.message);
      return;
    }
    if (!mounted) return;
    final host = scope == 'coingecko'
        ? 'api.coingecko.com'
        : Uri.parse(scope.substring(5)).host;
    if (present) {
      final selected = await actions('$title密钥', [
        ('replace', '更换密钥', Icons.key_rounded),
        ('remove', '移除密钥', Icons.delete_outline_rounded),
      ], destructive: 'remove');
      if (selected == null || !mounted) return;
      if (selected == 'remove') {
        if (!await confirmAction(
          '移除 $title 密钥？',
          '清除这台设备上 $host 的密钥。',
          action: '移除',
          danger: true,
        )) {
          return;
        }
        try {
          if (await accessKey<bool>(scope, 'remove') != true) {
            throw const ServiceFailure('移除失败');
          }
          if (scope.startsWith('chat:')) setPreference('respondOnline', false);
          notice('密钥已移除');
        } on ServiceFailure catch (e) {
          notice(e.message);
        }
        return;
      }
    }
    final key = await input(
      '$title密钥',
      hint: 'API Key',
      obscure: true,
      max: 4096,
      note: '仅用于 $host。存入本机，不随账本导出。',
      check: (s) =>
          s.isEmpty || RegExp(r'[^\x21-\x7e]').hasMatch(s) ? '请检查密钥格式' : null,
    );
    if (key == null || !mounted) return;
    try {
      if (await accessKey<bool>(scope, 'write', key) != true) {
        throw const ServiceFailure('保存失败');
      }
      notice('密钥已保存');
    } on ServiceFailure catch (e) {
      notice(e.message);
    }
  }

  Future<void> quoteEditor(String code) async {
    if (classic) return editClassicRate(code);
    final r = book.rates[code];
    final s = coinIds.containsKey(code) ? Online.coins : Online.fiat;
    final cached = book.options['cached.$code'];
    final value = await panel<int>(
      '${currencies[code]}  ·  $code',
      (ctx) => Column(
        children: [
          if (r != null)
            _Section([
              _Option(
                '1 $code 折合',
                null,
                value: '¥${rawUnits(r.micros, 6, group: true)}',
              ),
              _Option('来源', null, value: r.from),
              _Option('更新时间', null, value: briefDate(r.date)),
            ]),
          _Section([
            _Option(
              '手动输入报价',
              () => Navigator.pop(ctx, 1),
              icon: Icons.edit_outlined,
            ),
            if (r?.manual == true && cached != null)
              _Option(
                '恢复在线报价',
                () => Navigator.pop(ctx, 2),
                value: '¥${rawUnits(cached['micros'], 6, group: true)}',
                icon: Icons.restore_rounded,
              ),
            _Option(
              '更新${s.label}',
              () => Navigator.pop(ctx, 3),
              icon: Icons.refresh_rounded,
            ),
          ], note: '只更新折合价格。已确认的交易保留入账金额。'),
        ],
      ),
    );
    if (!mounted || value == null) return;
    if (value == 1) {
      await quote(code);
    }
    if (value == 2) {
      change(() => online.useOnline(book, code));
    }
    if (value == 3) {
      if (!await allow(s)) return;
      final text = await refreshQuotes(s);
      if (!mounted) return;
      if (text != null) await confirmAction(s.label, text, action: '知道了');
    }
  }

  bool _currentQuoteBook(LedgerBook target) {
    if (!mounted || !identical(book, target)) return false;
    final lib = widget.library;
    return lib == null || !lib.switching && identical(lib.book, target);
  }

  // The public response can arrive during a fast fling. Never sort the
  // ledger or validate a portfolio on a frame already moving the ticket.
  // Wait only for scheduled motion and bound the wait on repeated drags.
  Future<void> _afterQuoteMotion(LedgerBook target) async {
    final binding = WidgetsBinding.instance;
    for (int i = 0; i < 90 && _currentQuoteBook(target); i++) {
      if (!binding.framesEnabled) return;
      final scrolling = tab == 0 ? scroll : pages[tab];
      final moving =
          scrolling?.positions.any((p) => p.isScrollingNotifier.value) ?? false;
      if (!position.isAnimating &&
          !moving &&
          !(interacting && binding.hasScheduledFrame)) {
        return;
      }
      await binding.endOfFrame;
    }
  }

  // Both providers can complete in the same frame. Persist the local
  // metadata together, without disturbing a second book or rebuilding the
  // active view for an error, cooldown, or unchanged conversion rate.
  void _queuePriceWrite(LedgerBook target) {
    final service = online;
    if (identical(_pendingPriceWrites[service], target)) return;
    _pendingPriceWrites[service] = target;
    void flush() {
      if (!identical(_pendingPriceWrites[service], target)) return;
      _pendingPriceWrites[service] = null;
      if (!_currentQuoteBook(target)) return;
      if (ledgerRevision.value != target.revision) change(() {});
      unawaited(persist());
    }

    final binding = WidgetsBinding.instance;
    if (binding.framesEnabled) {
      binding.addPostFrameCallback((_) => flush());
      binding.ensureVisualUpdate();
    } else {
      unawaited(Future<void>.microtask(flush));
    }
  }

  Future<String?> refreshQuotes(
    Online s, {
    bool manual = true,
    bool forBill = false,
  }) async {
    if (!mounted ||
        !_currentQuoteBook(book) ||
        updating.contains(s) ||
        !online.enabled(s) ||
        (!manual && !online.due(s, book.options, forBill: forBill))) {
      return null;
    }
    final b = book;
    updating.add(s);
    for (final notify in _priceObservers[online] ?? const <VoidCallback>{}) {
      notify();
    }
    var dirty = false;
    try {
      final n = await online.update(
        s,
        b,
        manual: manual,
        forBill: forBill,
        canApply: () => _currentQuoteBook(b),
        beforeApply: manual ? null : () => _afterQuoteMotion(b),
      );
      if (!_currentQuoteBook(b)) return null;
      dirty = true;
      b.options.remove('issue.${s.name}');
      if (s == Online.fiat &&
          !b.demo &&
          b.options['postDue'] == true &&
          dayOffset(DateTime.now()) == 0 &&
          b.plans.values.any((p) => p.auto && p.settleCny)) {
        if (identical(b, book)) {
          _autoBills(parseDate(b.options['autoFrom'] ?? '') ?? 0);
        }
      }
      return '已更新 $n 项${b.rates.entries.any((e) => e.value.manual && coinIds.containsKey(e.key) == (s == Online.coins)) ? '，保留手动报价' : ''}';
    } on ServiceCancelled {
      return null;
    } catch (e) {
      if (!manual) await _afterQuoteMotion(b);
      if (!_currentQuoteBook(b) || !online.enabled(s)) return null;
      dirty = true;
      final message = e is ServiceFailure ? e.message : '更新失败，沿用已保存的报价';
      b.options['issue.${s.name}'] = message;
      return message;
    } finally {
      updating.remove(s);
      if (_currentQuoteBook(b)) {
        if (dirty) _queuePriceWrite(b);
        for (final notify
            in _priceObservers[online] ?? const <VoidCallback>{}) {
          notify();
        }
      }
    }
  }

  Future<void> refreshOnline() async {
    if (!mounted || widget.library == null) return;
    if (prefs['ratesAuto'] == true) {
      for (final s in [Online.fiat, Online.coins]) {
        unawaited(refreshQuotes(s, manual: false));
      }
    }
    if (_automaticUpdates) unawaited(_checkInForeground());
  }

  Future<void> ratesPage() async {
    if (classic) return classicRates();
    final status = <Online, String>{};
    final pending = <Online>{};
    await panel(
      '汇率与币价',
      (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          void update() {
            if (ctx.mounted) refresh(() {});
          }

          Future<void> sync(Online s) async {
            if (pending.contains(s) || !await allow(s) || !ctx.mounted) return;
            pending.add(s);
            update();
            final result = await refreshQuotes(s);
            if (result != null) status[s] = result;
            pending.remove(s);
            update();
          }

          String ratio(String code) {
            if (code == book.base) return '1';
            if (book.rate(code) == null) return '待填写';
            final price = book.rate(code)! / book.rate(book.base)!;
            return price.toStringAsPrecision(6);
          }

          return Column(
            children: [
              _Section([
                _Option(
                  '本位币',
                  () async {
                    await selectBase();
                    update();
                  },
                  value: '${currencies[book.base]}  ${book.base}',
                  icon: Icons.currency_exchange_rounded,
                ),
              ], note: '本金和流水保留原币。汇总按入账时的人民币金额折算。'),
              _Section([
                for (final s in [Online.fiat, Online.coins])
                  _Option(
                    '更新${s.label}',
                    () => sync(s),
                    value: pending.contains(s) || updating.contains(s)
                        ? '更新中'
                        : briefDate(book.options['success.${s.name}']),
                    icon: Icons.refresh_rounded,
                  ),
                _Option(
                  'CoinGecko 密钥',
                  () => configureToken('coingecko', 'CoinGecko'),
                  value: '可选',
                  icon: Icons.key_rounded,
                ),
                _Option('联网设置', () async {
                  await onlinePage();
                  update();
                }, icon: Icons.language_rounded),
              ], space: 0),
              for (final s in [Online.fiat, Online.coins])
                if (status[s] != null ||
                    book.options['issue.${s.name}'] != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '${s.label}  ·  ${status[s] ?? book.options['issue.${s.name}']}',
                      style: type(13, color: ctx.secondary),
                    ),
                  ),
              sources(),
              for (final coins in [false, true])
                _Section([
                  for (final entry in currencies.entries)
                    if (entry.key != book.base &&
                        coinIds.containsKey(entry.key) == coins)
                      _Option(
                        '${entry.value}  ${entry.key}',
                        entry.key == 'CNY'
                            ? null
                            : () async {
                                await quoteEditor(entry.key);
                                update();
                              },
                        value:
                            '${ratio(entry.key)}${book.rates[entry.key]?.manual == true ? ' · 手动' : ''}',
                      ),
                ], title: coins ? '数字资产' : '1 单位折合 ${book.base}'),
            ],
          );
        },
      ),
    );
  }

  Future<void> aboutPage() => classicAbout();
}
