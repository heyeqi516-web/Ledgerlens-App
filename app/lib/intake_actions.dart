part of 'main.dart';

extension _IntakeActions on _ComposerState {
  Future<void> correctSpeech(String text) async {
    final corrected = await owner.reviewTranscript(text);
    if (mounted && corrected != null && corrected.trim().isNotEmpty) {
      await dictateEntry(transcript: corrected);
    }
  }

  // Show the keypad immediately. Late suggestions are scoped to this draft
  // and disappear as soon as the user starts editing or leaves the page.
  Future<void> refineEntry() async {
    final draft = recognition;
    final text = draft?.transcript;
    if (draft == null ||
        text == null ||
        owner.hidden ||
        draft.recognizedShop ||
        draft.items.isNotEmpty ||
        (draft.incomplete &&
            draft.candidates.length > 1 &&
            owner.localSemantics) ||
        busy ||
        (!owner.online.canCleanSpeech && !owner.localSemantics)) {
      return;
    }
    final local = owner.localSemantics;
    final epoch = owner.privacyEpoch.value;
    final source = book;
    final stamp = owner.prefs['speechCleanup'];
    final token = ++speechGeneration;
    bool current() =>
        mounted &&
        !done &&
        !busy &&
        speechGeneration == token &&
        identical(book, source) &&
        identical(recognition, draft) &&
        epoch == owner.privacyEpoch.value &&
        !owner.hidden &&
        owner.prefs['speechCleanup'] == stamp &&
        (local || owner.online.canCleanSpeech) &&
        ModalRoute.of(context)?.isCurrent == true;
    if (!current()) return;
    displayIntake(() {
      refining = true;
      refinementError = null;
      suggestion = null;
    });
    IntakeDraft? proposed;
    String? failure;
    try {
      final response =
          await (local
                  ? device.invokeMethod<String>('semanticSuggest', text)
                  : owner.online.cleanSpeech(text, permitted: current))
              .timeout(const Duration(seconds: 8));
      if (!current()) return;
      if (response == null) {
        failure = local ? '模型未就绪' : '整理不可用';
      } else if (local) {
        proposed = draft.suggestedTitle(book, response);
      } else {
        final result = IntakeDraft.parse(book, response, review: true);
        if (draft.incomplete) {
          // A shortened utterance may identify the item. The user must
          // still choose or type the actual price.
          if (draft.candidates.contains(result.amount) &&
              result.income == draft.income &&
              result.day == draft.day &&
              result.account == draft.account) {
            proposed = draft.suggestedTitle(book, result.title);
          }
        } else if (!result.incomplete) {
          final shorter = draft.refined(book, response);
          if (shorter.title != draft.title &&
              text.toLowerCase().contains(shorter.title.toLowerCase())) {
            proposed = shorter;
          }
        }
      }
    } on FormatException {
      /* A malformed suggestion has no authority. */
    } on Exception {
      failure = '未能整理';
    } finally {
      if (mounted && speechGeneration == token) {
        final visible = current();
        displayIntake(() {
          refining = false;
          suggestion = visible ? proposed : null;
          refinementError = visible ? failure : null;
        });
      }
    }
  }

  Widget intakeActions(BuildContext ctx) {
    final draft = recognition!;
    final text = draft.transcript;
    final incomplete = amount.isEmpty && draft.incomplete;
    final prompt = suggestion;
    final choosing = incomplete && draft.candidates.isNotEmpty;
    if (owner.hidden ||
        this.unit != 'CNY' ||
        (text == null && !incomplete) ||
        (!incomplete && !replaceAmount && amount.isNotEmpty)) {
      return const SizedBox.shrink();
    }
    Future<void> configureSpeech() async {
      if (await owner.speechSettings() && mounted) {
        displayIntake(() {
          refinementError = null;
        });
        await refineEntry();
      }
    }

    return SizedBox(
      height: 46,
      child: Row(
        children: [
          const SizedBox(width: 8),
          Expanded(
            child: text != null && !choosing && prompt == null
                ? Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => correctSpeech(text),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          text,
                          style: type(14, color: ctx.secondary),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  )
                : ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      if (choosing)
                        for (final n in draft.candidates)
                          TextButton(
                            key: Key('intake-price-$n'),
                            onPressed: () => refresh(() {
                              final item = draft.items[n];
                              if (item != null &&
                                  title.isEmpty &&
                                  flow == Flow.expense &&
                                  pickedShop == null) {
                                title = item.title;
                                if (item.category != null) cat = item.category!;
                                expandedCategory = null;
                              }
                              enterAmount(rawUnits(n, 2));
                              replaceAmount = true;
                            }),
                            child: Text(
                              draft.items[n] == null
                                  ? cash(n, 'CNY')
                                  : '${draft.items[n]!.title} ¥${rawUnits(n, 2)}',
                              style: type(
                                15,
                                weight: semibold,
                                color: ctx.link,
                              ),
                            ),
                          ),
                      if (prompt != null)
                        TextButton.icon(
                          key: const Key('intake-suggest'),
                          onPressed: () => refresh(() {
                            title = prompt.title;
                            if (prompt.category != null) cat = prompt.category!;
                            pickedShop = expandedCategory = null;
                          }),
                          icon: Icon(
                            Icons.auto_awesome_rounded,
                            size: 16,
                            color: ctx.link,
                          ),
                          label: Text(
                            prompt.title,
                            style: type(15, weight: semibold, color: ctx.link),
                          ),
                        ),
                      if (text == null && draft.candidates.isEmpty)
                        Center(
                          child: Text(
                            '未读到实付金额',
                            style: type(14, color: ctx.secondary),
                          ),
                        ),
                    ],
                  ),
          ),
          if (text != null) ...[
            if (refining)
              const SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(strokeWidth: 1.5),
              )
            else if (incomplete ||
                refinementError != null ||
                (draft.category == null && !draft.recognizedShop))
              IconButton(
                tooltip: refinementError ?? '语音整理',
                key: const Key('entry-cleanup'),
                onPressed: configureSpeech,
                icon: Icon(
                  refinementError != null
                      ? Icons.error_outline_rounded
                      : Icons.auto_awesome_outlined,
                  size: 19,
                  color: ctx.link,
                ),
              ),
            TextButton(
              onPressed: () => correctSpeech(text),
              child: Text(
                ctx.uiLabel('改文字'),
                style: type(14, weight: semibold, color: ctx.link),
              ),
            ),
          ],
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}
