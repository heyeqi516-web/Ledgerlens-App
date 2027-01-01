part of 'main.dart';

class _Assistant extends StatefulWidget {
  const _Assistant(this.owner, this.initial) : practiceBook = null;
  _Assistant.practice(this.owner, LedgerBook demo)
    : assert(demo.demo),
      initial = '',
      practiceBook = demo;

  // Bind to the example that opened the exercise. Its archive is in-memory
  // only, even if the host has chat history or an online service enabled.
  final LedgerBook? practiceBook;
  final _OverviewState owner;
  final String initial;
  @override
  State<_Assistant> createState() => _AssistantState();
}

class _AssistantState extends State<_Assistant> {
  _OverviewState get owner => widget.owner;
  bool get practice => widget.practiceBook != null;
  LedgerBook get book => widget.practiceBook ?? owner.book;
  final question = TextEditingController();
  final scroll = ScrollController();
  late ChatArchive archive = _storedHistory();
  ChatArchive _storedHistory() => ChatArchive(
    !practice && owner.prefs['rememberChat'] != false
        ? (book.options['questions'] as List? ?? []).whereType<Json>()
        : const [],
  );
  Iterable<Json> get history => archive.inMode(useOnline);
  late String thread;
  late bool _displayOnline;
  String? _onlineThread;
  String _onlineDraft = '';
  late AiDestination _draftFor;
  int _counter = 0;
  String _freshId() => '${DateTime.now().microsecondsSinceEpoch}-${++_counter}';
  String _latest() =>
      history.lastOrNull?['conversation'] as String? ?? _freshId();
  Iterable<Json> get threadHistory =>
      history.where((e) => e['conversation'] == thread);
  bool switching = false;
  ChatReadSession? _readSession;
  Json? _blockedChange;
  int? _blockedEpoch;
  // A suggested change belongs to one visible session and revision. Never
  // recreate a save action from restored history or from Markdown.
  var proposals = Expando<_ChatChange>();
  bool reviewing = false;
  int? _pendingEpoch;
  bool get busy => _pendingEpoch == owner.privacyEpoch.value;
  Json? _pendingChat;
  Json? get pendingChat => busy ? _pendingChat : null;

  void _invalidateRequest() {
    _readSession = null;
    _blockedChange = null;
    proposals = Expando<_ChatChange>();
    _pendingEpoch = null;
    _pendingChat = null;
  }

  void selectConversation(String id) {
    setState(() {
      _invalidateRequest();
      thread = id;
      question.clear();
    });
    followChat();
  }

  void _retentionChanged() {
    if (!mounted) return;
    setState(() {
      _invalidateRequest();
      archive = _storedHistory();
      _onlineThread = null;
      thread = _freshId();
      // Drafts have not been sent. Keep the current text and let the
      // existing mode and destination checks protect the online draft.
    });
  }

  void refreshChatSettings() {
    if (!mounted) return;
    setState(() {
      _invalidateRequest();
      if (_draftFor != owner.online.assistant) {
        _onlineDraft = '';
        if (_displayOnline) question.clear();
        _draftFor = owner.online.assistant;
      }
      if (useOnline == _displayOnline) return;
      if (_displayOnline) {
        _onlineThread = thread;
        _onlineDraft = question.text;
        _draftFor = owner.online.assistant;
      }
      _displayOnline = useOnline;
      thread = useOnline ? _onlineThread ?? _latest() : _freshId();
      // Switching to local always starts empty. No draft can cross from
      // local to online, or follow a change of service without a new choice.
      question.text = useOnline && _draftFor == owner.online.assistant
          ? _onlineDraft
          : '';
    });
    followChat();
  }

  @override
  void initState() {
    super.initState();
    _draftFor = owner.online.assistant;
    if (!practice) owner._chatRetention.addListener(_retentionChanged);
    _displayOnline = useOnline;
    thread = _latest();
    if (widget.initial.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (useOnline) {
          question.text = widget.initial;
        } else {
          ask(widget.initial);
        }
      });
    }
  }

  @override
  void dispose() {
    if (!practice) owner._chatRetention.removeListener(_retentionChanged);
    question.dispose();
    scroll.dispose();
    super.dispose();
  }

  void save() {
    if (practice ||
        owner._chatRetention.saving ||
        owner.prefs['rememberChat'] == false) {
      return;
    }
    book.options['questions'] = archive.snapshot();
    unawaited(owner.persist());
  }

  Future<void> openLedgerAccess() async {
    if (busy || reviewing || switching || !useOnline || owner.hidden) return;
    final pending = _blockedChange;
    final epoch = owner.privacyEpoch.value;
    final service = owner.online.assistant;
    final ledger = book;
    await owner.chooseLedgerAccess(context);
    if (!mounted ||
        !useOnline ||
        owner.hidden ||
        epoch != owner.privacyEpoch.value ||
        !identical(book, ledger) ||
        service != owner.online.assistant) {
      return;
    }
    setState(() {
      if (!owner.online.canPropose) {
        proposals = Expando<_ChatChange>();
        return;
      }
      if (pending != null &&
          identical(_blockedChange, pending) &&
          epoch == _blockedEpoch &&
          threadHistory.contains(pending)) {
        final prompt = pending['ask'] as String;
        if (question.text.isEmpty && explicitPost(prompt)) {
          question.value = TextEditingValue(
            text: prompt,
            selection: TextSelection.collapsed(offset: prompt.length),
          );
        }
        pending['reply'] = '已开启「修改需批准」，每笔都由你确认。';
        _blockedChange = null;
        save();
      }
    });
  }

  void refreshReceipt() => setState(() {});

  void finishProposal(Json item, Entry posted, bool add) {
    if (!mounted) return;
    setState(() {
      proposals[item] = null;
      _readSession?.bind([posted]);
      item['reply'] =
          '${add ? "已记一笔" : "已修改"} · ${posted.title} · ${posted.amount(false)}';
      item['count'] = 1;
      item['evidence'] = [posted.planned ? posted.occurrenceKey : posted.id];
      save();
    });
    followChat();
  }

  Future<void> chooseEffort() async {
    await owner.pickEffort();
    if (mounted) setState(() {});
  }

  bool get useOnline =>
      !practice &&
      owner.online.enabled(Online.chat) &&
      owner.prefs['respondOnline'] == true;
  void followChat() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients) return;
      if (owner.reduce) {
        scroll.jumpTo(0);
      } else {
        scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 230),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  Future<void> ask(String value, {String? localQuery}) async {
    final text = value.trim();
    if (!mounted ||
        switching ||
        reviewing ||
        busy ||
        text.isEmpty ||
        owner.hidden ||
        owner._chatRetention.saving) {
      return;
    }
    if (practice && !book.demo) return;
    if (resemblesApiKey(text)) {
      owner.notice(const SecretInPrompt().message);
      return;
    }
    final initialBook = book, epoch = owner.privacyEpoch.value;
    final sentOnline = useOnline;
    final sentThread = sentOnline ? thread : _freshId();
    final request = {'ask': text, 'day': stamp(today), 'time': clockTime()};
    final service = owner.online.assistant;
    bool current() =>
        mounted &&
        owner.mounted &&
        identical(book, initialBook) &&
        identical(request, _pendingChat) &&
        sentOnline == useOnline &&
        sentThread == thread &&
        (!sentOnline || service == owner.online.assistant) &&
        !owner.hidden &&
        epoch == owner.privacyEpoch.value;
    late final answer = book.answer(
      localQuery ?? text,
      cached: practice ? null : owner.stats,
    );
    late final local = owner.classic ? classicReply(answer) : answer.text;
    String? response;
    String? action;
    LedgerPlot? plot;
    _ChatChange? change;
    bool localTool = false;
    bool suggestAccess = false;
    final revision = book.revision;
    void draw(ChartQuery query) {
      final data = query.calculate(
        book,
        practice ? SpendingIndex(book.all) : owner.stats,
        localQuery ?? text,
      );
      response = data.caption;
      plot = data.plot;
      localTool = true;
    }

    void help(String topic) {
      final info = ledgerHelp[topic]!;
      action = info.$1;
      response = info.$2;
      localTool = true;
    }

    var source = '本机';
    String? audience;
    final original = question.text.trim() == text ? question.text : '';
    bool permitted() => current() && sentOnline;
    final pendingReview =
        sentOnline &&
        threadHistory.any((e) => proposals[e]?.valid(this) == true);
    final cancelReview =
        pendingReview &&
        RegExp(
          r'^(?:那|还是|你|请|先|嗯|我)*(?:不用|不了|不必|不想|算了|取消|别|不要|先不|不删|不改|停下|cancel|never mind)',
          caseSensitive: false,
        ).hasMatch(text);
    setState(() {
      if (pendingReview && (cancelReview || explicitPost(text))) {
        proposals = Expando<_ChatChange>();
      }
      thread = sentThread;
      _pendingEpoch = epoch;
      _pendingChat = request;
    });
    if (original.isNotEmpty) question.clear();
    followChat();
    try {
      if (cancelReview) {
        _readSession?.track(null, null);
        response = '已取消，账本没有变动。';
        localTool = true;
      } else if (sentOnline &&
          asksAboutChanges(text) &&
          owner.online.canPropose) {
        response = '可以新增、修改或删除单笔收支。你核对并确认后才会生效。';
        localTool = true;
      } else if (sentOnline &&
          !owner.online.canPropose &&
          (explicitPost(text) || asksAboutChanges(text))) {
        suggestAccess = true;
        response = explicitPost(text)
            ? '当前只读。改账请选择「修改需批准」。'
            : '开启「修改需批准」后，可以逐笔核对新增、修改和删除。';
        localTool = true;
      } else if (useOnline) {
        try {
          final destination = conversationScope(owner.online);
          final existing = _readSession;
          final session =
              existing != null &&
                  existing.matches(book, sentThread, destination, epoch)
              ? existing
              : (_readSession = ChatReadSession(
                  book,
                  sentThread,
                  destination,
                  epoch,
                ));
          final plan = await owner.online.planQuestion(
            text,
            book,
            permitted: permitted,
            focus: session.focus,
            session: session,
          );
          if (!mounted ||
              !permitted() ||
              ModalRoute.isCurrentOf(context) != true) {
            return;
          }
          if (plan.help != null || plan.chart != null || plan.answer != null) {
            session.track(null, null);
          }
          if (plan.help case final topic?) {
            help(topic);
            if (plan.moreHelp case final extra?) {
              response = '$response\n\n${ledgerHelp[extra]!.$2}';
            }
          } else if (plan.chart case final chart?) {
            draw(chart);
          } else if (plan.proposal case final suggestion?) {
            if (!owner.online.canPropose || revision != book.revision) {
              throw const ServiceCancelled();
            }
            final proposal = _ChatChange(
              suggestion,
              book,
              service,
              epoch,
              revision,
              sentThread,
            );
            response = proposal.summary(owner.stats);
            session.bind(proposal.available ? proposal.choices : const []);
            if (proposal.available) change = proposal;
            localTool = true;
          } else if (plan.answer != null) {
            response = plan.answer;
            localTool = explicitPost(text);
          } else {
            final payload = await owner.approveChatData(
              text,
              plan,
              plan.fields.contains(ChatField.memory)
                  ? conversationTurns(history, sentThread, destination)
                  : const [],
              current: permitted,
              session: session,
            );
            if (payload == null || !permitted()) {
              if (current() && question.text.isEmpty) question.text = original;
              return;
            }
            if (payload.isNotEmpty) {
              response = await owner.online.answerOnline(
                payload,
                permitted: permitted,
              );
            }
          }
          if (response != null && !localTool) {
            source = owner.online.title;
            audience = destination;
          }
        } on SecretInPrompt catch (e) {
          if (current()) {
            owner.notice(e.message);
            if (question.text.isEmpty) question.text = original;
          }
          return;
        } on ServiceCancelled {
          return;
        } catch (e) {
          if (current()) _readSession?.track(null, null);
          final topic = localGuide(text);
          if (topic != null && !explicitPost(text)) {
            help(topic);
          } else if (explicitPost(text)) {
            response = e is ServiceFailure ? e.message : '没能定位这笔记录，请再说一下日期和名称。';
            localTool = true;
          } else {
            response =
                '${e is ServiceFailure ? e.message : "无法连接服务商"}，已用本机回答。\n$local';
          }
        }
      } else if (owner.classic && !owner.reduce) {
        await Future<void>.delayed(const Duration(milliseconds: 180));
      }
      if (!current()) return;
      if (!sentOnline) {
        final topic = localGuide(localQuery ?? text);
        final localChart = ChartQuery.local(book, localQuery ?? text);
        if (topic != null) {
          help(topic);
        } else if (localChart != null) {
          draw(localChart);
        }
      }
      final offerOnline =
          !sentOnline &&
          !practice &&
          !localTool &&
          (!answer.supported || needsAgent(text));
      if (offerOnline && !answer.supported) response = '本机暂时答不了这个问题。';
      response ??= local;
      if (!current()) return;
      setState(() {
        final ordinary = !practice && !localTool && audience == null;
        final row = <String, dynamic>{
          ...request,
          if (plot != null) 'chart': plot!.encode(),
          if (offerOnline) 'tryOnline': true,
          'online': sentOnline,
          'conversation': sentThread,
          'audience': ?audience,
          'reply': response,
          'source': source,
          'action': practice ? '' : action ?? (ordinary ? answer.action : ''),
          'count': ordinary ? answer.rows.length : 0,
          if (ordinary && answer.rows.length <= 3000)
            'evidence': [
              for (final e in answer.rows) e.planned ? e.occurrenceKey : e.id,
            ],
          if (ordinary && answer.rows.length > 3000) 'long': true,
        };
        _blockedChange = suggestAccess ? row : null;
        _blockedEpoch = epoch;
        if (change != null) proposals[row] = change;
        archive.add(row);
        save();
      });
      followChat();
    } finally {
      if (mounted && identical(_pendingChat, request)) {
        setState(() {
          _pendingEpoch = null;
          _pendingChat = null;
        });
      }
    }
  }

  Future<void> evidence(Json item) async {
    if (!mounted || owner.hidden) return;
    if (item['long'] == true) {
      await owner.browse('当前匹配', book.answer(item['ask']).rows);
      return;
    }
    final rows = <Entry>[];
    for (final id in (item['evidence'] as List? ?? const []).cast<String>()) {
      if (book.records[id] case final e?) {
        rows.add(e);
        continue;
      }
      final parts = id.split('@');
      if (parts.length != 2) continue;
      final d = parseDate(parts[1]);
      final p = book.plans[parts.first];
      if (d == null || p == null) continue;
      rows.addAll(book.occurrences(p, d, d));
    }
    await owner.browse(
      rows.length == item['count'] ? '相关流水' : '仍在账本中的记录',
      rows,
    );
  }

  Future<void> clear() async {
    if (busy || history.isEmpty || owner.hidden) return;
    final online = useOnline;
    final epoch = owner.privacyEpoch.value;
    final title = online ? context.uiLabel('在线') : context.uiLabel('本机');
    if (!await owner.confirmAction(
          context.english ? 'Clear $title chats?' : '清空$title对话？',
          context.english
              ? 'Other chats and ledger entries will stay.'
              : '另一种模式的对话和账本流水会保留。',
          action: context.english ? 'Clear' : '清空',
          danger: true,
        ) ||
        !mounted ||
        online != useOnline ||
        owner.hidden ||
        epoch != owner.privacyEpoch.value) {
      return;
    }
    setState(() {
      archive.clear(online: online);
      _invalidateRequest();
      thread = _freshId();
      save();
    });
  }

  Widget bubble(String message, {bool user = false, Json? item}) {
    return Align(
      alignment: user ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: EdgeInsets.fromLTRB(user ? 42 : 0, 0, user ? 0 : 23, 12),
        padding: const EdgeInsets.fromLTRB(16, 13, 16, 14),
        decoration: BoxDecoration(
          color: user ? context.text : context.surface,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(22),
            topRight: const Radius.circular(22),
            bottomLeft: Radius.circular(user ? 22 : 6),
            bottomRight: Radius.circular(user ? 6 : 22),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!user && item?['audience'] != null)
              _ChatMarkdown(message)
            else
              Text(
                message,
                style: type(
                  16,
                  height: 1.55,
                  color: user ? context.surface : context.text,
                ),
              ),
            if (item != null && !user) ...chatAttachments(item),
            if (item != null &&
                (item['count'] > 0 || item['action'] != '')) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 7,
                runSpacing: 6,
                children: [
                  if (item['count'] > 0)
                    _Button(
                      '查看 ${item['count']} 笔',
                      () => evidence(item),
                      small: true,
                    ),
                  if (item['action'] != '')
                    _Button(
                      item['action'],
                      () => Navigator.pop(context, item['action']),
                      small: true,
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (practice || owner.classic) return classicBody(context);
    final visible = threadHistory.toList();
    final hidden = owner.hidden;
    return Scaffold(
      backgroundColor: context.sheet,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              mix(context.sheet, context.accent, context.dark ? .07 : .10),
              context.sheet,
              context.sheet,
            ],
            stops: const [0, .36, 1],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 7, 12, 8),
                child: Row(
                  children: [
                    ActionIcon(
                      Icons.arrow_back_ios_new_rounded,
                      '返回',
                      () => Navigator.pop(context),
                      fill: context.surface,
                      raised: true,
                      size: 19,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('助手', style: type(21, weight: strong)),
                          const SizedBox(height: 1),
                          Text(
                            useOnline
                                ? '${owner.online.title} · 账本按需授权'
                                : '本机问答  ·  不联网',
                            style: type(12.5, color: context.secondary),
                          ),
                        ],
                      ),
                    ),
                    ActionIcon(Icons.tune_rounded, '助手设置', () async {
                      if (busy) return;
                      await owner.assistantSettings(inside: true);
                      refreshChatSettings();
                    }, size: 20),
                    ActionIcon(
                      Icons.delete_outline_rounded,
                      '清空对话',
                      clear,
                      raised: true,
                      fill: context.surface,
                      size: 21,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: hidden
                    ? Center(child: owner.emptyMessage('金额已隐藏，问答记录已收起'))
                    : visible.isEmpty
                    ? ListView(
                        padding: const EdgeInsets.fromLTRB(19, 18, 19, 15),
                        children: [
                          bubble('可以问我这月花了多少、哪类开销最大，也可以查账户和预算。'),
                          Text(
                            '对话只存在本机',
                            style: type(12.5, color: context.secondary),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      )
                    : ListView.builder(
                        controller: scroll,
                        reverse: true,
                        itemCount: visible.length,
                        padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemBuilder: (ctx, index) {
                          final item = visible[visible.length - index - 1];
                          return Column(
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                child: Text(
                                  '${item['day'] == stamp(today) ? '今天' : item['day']}  ${item['time']}',
                                  style: type(12, color: ctx.secondary),
                                ),
                              ),
                              bubble(item['ask'], user: true),
                              if (item['source'] != null &&
                                  item['source'] != '本机')
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    item['source'],
                                    style: type(12.5, color: context.secondary),
                                  ),
                                ),
                              bubble(item['reply'], item: item),
                            ],
                          );
                        },
                      ),
              ),
              if (busy && ModalRoute.isCurrentOf(context) == true)
                const LinearProgressIndicator(),
              if (!hidden) ...[
                SizedBox(
                  height: 39,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 15),
                    children: [
                      for (final prompt in [
                        '这个月花了多少？',
                        '预算还剩多少？',
                        '哪类支出最多？',
                        '还有哪些周期账单待扣？',
                        '上个月咖啡花了多少？',
                        '怎么备份？',
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 7),
                          child: _Button(
                            prompt,
                            () => ask(prompt),
                            small: true,
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(15, 10, 12, 13),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: TextField(
                          key: const Key('assistant-query'),
                          autocorrect: false,
                          enableIMEPersonalizedLearning: false,
                          hintLocales: context.writingLocales,
                          controller: question,
                          textInputAction: TextInputAction.send,
                          maxLength: 500,
                          onSubmitted: ask,
                          minLines: 1,
                          maxLines: 4,
                          style: type(16, height: 1.35),
                          decoration: InputDecoration(
                            hintText: '问问你的账本…',
                            counterText: '',
                            filled: true,
                            fillColor: context.surface,
                            contentPadding: const EdgeInsets.fromLTRB(
                              18,
                              15,
                              16,
                              15,
                            ),
                            border: OutlineInputBorder(
                              borderSide: BorderSide.none,
                              borderRadius: BorderRadius.circular(25),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      ActionIcon(
                        Icons.arrow_upward_rounded,
                        '发送',
                        () => ask(question.text),
                        fg: context.surface,
                        fill: context.text,
                        raised: true,
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
