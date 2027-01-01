part of 'main.dart';

// Every successful transition starts a fresh conversation, even if the
// switch changes twice before the settings route closes. Listeners never
// observe a tentative deletion or promote a temporary chat to saved history.
class _ChatRetention extends ChangeNotifier {
  bool saving = false;

  Future<void> toggle(_OverviewState owner, BuildContext ctx) async {
    if (saving) return;
    final ledger = owner.book;
    final prefs = owner.prefs;
    final prior = prefs['rememberChat'];
    final keep = prior != false;
    if (keep &&
        !await owner.confirmAction(
          '关闭并清空当前账本的对话？',
          '清空后无法恢复。账本流水会保留。',
          action: '清空',
          danger: true,
        )) {
      return;
    }
    if (!owner.mounted ||
        !ctx.mounted ||
        saving ||
        !identical(ledger, owner.book) ||
        prefs['rememberChat'] != prior) {
      return;
    }
    saving = true;
    try {
      final removed = keep ? ledger.options.remove('questions') : null;
      prefs['rememberChat'] = !keep;
      final saved = await owner.persist();
      if (!owner.mounted || !identical(ledger, owner.book)) return;
      if (!saved && owner.widget.library?.failedStage != WriteStage.backup) {
        if (removed != null) ledger.options['questions'] = removed;
        if (prior == null) {
          prefs.remove('rememberChat');
        } else {
          prefs['rememberChat'] = prior;
        }
        owner.notice('保存失败，请重试');
        return;
      }
      notifyListeners();
    } finally {
      saving = false;
    }
  }
}

extension _AssistantSetup on _OverviewState {
  Future<void> assistantSettings({bool inside = false}) =>
      classicAssistantSettings(showAssistant: !classic && !inside);
}
