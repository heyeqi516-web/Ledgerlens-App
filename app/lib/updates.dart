part of 'main.dart';

const _updateMirror = 'https://sierror.lanzout.com/b0j25q14d';
const _mirrorCode = '5n00';

class _ReleaseSession {
  Timer? delay;
  bool presenting = false;
  final requests = <String, Future<LedgerRelease>>{};
}

// A reminder is scoped to one published tag in one repository. Browsing a
// skipped release manually never opts the user back into automatic checks.
extension _ReleaseUpdates on _OverviewState {
  bool get _automaticUpdates =>
      prefs['updatesAuto'] == true && online.enabled(Online.updates);

  void _resetReleaseState() {
    _releaseSession.delay?.cancel();
    for (final key in const [
      'releaseVersion',
      'releaseInfo',
      'releaseSkip',
      'releaseLater',
      'success.updates',
      'attempt.updates',
    ]) {
      prefs.remove(key);
    }
  }

  LedgerRelease? get _pendingRelease {
    final repo = prefs['releaseRepo'];
    final tag = prefs['releaseVersion'];
    if (repo is! String ||
        !repositoryName(repo) ||
        tag is! String ||
        !newerVersion(tag, appVersion)) {
      return null;
    }
    final saved = prefs['releaseInfo'];
    final restored = saved is Json ? LedgerRelease.fromJson(saved) : null;
    if (restored != null && restored.repo == repo && restored.version == tag) {
      return restored;
    }
    // 1.1.1 and earlier saved only a tag. Never infer an APK or its digest.
    return LedgerRelease(
      repo: repo,
      version: tag,
      url: 'https://github.com/$repo/releases/tag/$tag',
      notes: '',
    );
  }

  String _identity(LedgerRelease release) =>
      '${release.repo}#${release.version}';

  bool _canRemind(LedgerRelease release) {
    if (prefs['releaseSkip'] == _identity(release)) return false;
    final later = prefs['releaseLater'];
    if (later is! Json || later['key'] != _identity(release)) return true;
    final at = later['at'];
    if (at is! int) return true;
    final elapsed = online.clock().millisecondsSinceEpoch - at;
    return elapsed < 0 || elapsed >= const Duration(days: 1).inMilliseconds;
  }

  void _rememberLater(LedgerRelease release) {
    prefs['releaseLater'] = {
      'key': _identity(release),
      'at': online.clock().millisecondsSinceEpoch,
    };
  }

  void deferUpdate(LedgerRelease release, {required bool skip}) {
    if (!mounted || release.repo != prefs['releaseRepo']) return;
    if (skip) {
      prefs['releaseSkip'] = _identity(release);
      prefs.remove('releaseLater');
    } else {
      prefs.remove('releaseSkip');
      _rememberLater(release);
    }
    unawaited(persist(settingsOnly: true));
  }

  Future<void> openUpdateMirror() async {
    if (prefs['releaseRepo'] != projectRepo) return;
    try {
      await Clipboard.setData(const ClipboardData(text: _mirrorCode));
    } catch (_) {
      if (mounted) {
        notice(context.english ? 'Code: $_mirrorCode' : '提取码 $_mirrorCode');
      }
    }
    if (mounted) await sourcePage(_updateMirror);
  }

  Future<void> _presentRelease(LedgerRelease release) async {
    if (!mounted ||
        _releaseSession.presenting ||
        prefs['releaseRepo'] != release.repo ||
        prefs['releaseVersion'] != release.version) {
      return;
    }
    _releaseSession.delay?.cancel();
    _releaseSession.presenting = true;
    // Swiping away is a quiet deferral too, including app switches to GitHub.
    _rememberLater(release);
    unawaited(persist(settingsOnly: true));
    try {
      await showUpdateSheet(release);
    } finally {
      _releaseSession.presenting = false;
    }
  }

  Future<void> _checkInForeground() async {
    if (!_automaticUpdates) return;
    if (online.due(Online.updates, prefs)) {
      await checkVersion(auto: true);
    }
    if (!mounted || !_automaticUpdates || _releaseSession.presenting) return;
    final release = _pendingRelease;
    if (release == null || !_canRemind(release)) return;
    _releaseSession.delay?.cancel();
    // Let deep links, permission sheets and the first-run guide take priority.
    // Keep the cached update for the next foreground if the user is editing.
    _releaseSession.delay = Timer(const Duration(milliseconds: 900), () {
      if (!mounted ||
          !_automaticUpdates ||
          !_canRemind(release) ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
          ModalRoute.isCurrentOf(context) != true ||
          _tourOpen ||
          _tourOffered ||
          tab != 0 ||
          interacting ||
          heldVoice != null ||
          diskIssue ||
          payments.open ||
          position.isAnimating ||
          (scroll.hasClients && scroll.position.isScrollingNotifier.value)) {
        return;
      }
      unawaited(_presentRelease(release));
    });
  }

  Future<LedgerRelease> _fetchRelease(String repo, bool once) async {
    prefs['attempt.updates'] = online.clock().toIso8601String();
    try {
      final release = await online.latestRelease(repo, once: once);
      if (mounted && prefs['releaseRepo'] == repo) {
        prefs['success.updates'] = online.clock().toIso8601String();
        prefs['releaseVersion'] = release.version;
        if (newerVersion(release.version, appVersion)) {
          prefs['releaseInfo'] = release.toJson();
        } else {
          prefs.remove('releaseInfo');
        }
      }
      return release;
    } finally {
      _releaseSession.requests.remove(repo);
      if (mounted && prefs['releaseRepo'] == repo) {
        unawaited(persist(settingsOnly: true));
      }
    }
  }

  Future<String> checkVersion({bool auto = false, BuildContext? origin}) async {
    final repo = prefs['releaseRepo'];
    if (repo is! String || !repositoryName(repo)) return '先设置 Ledger 的发布仓库';
    final en = !auto && context.english;
    final once = !auto && !_automaticUpdates;
    bool current() =>
        mounted &&
        prefs['releaseRepo'] == repo &&
        (origin == null ||
            origin.mounted && ModalRoute.isCurrentOf(origin) == true);
    if (once &&
        !await confirmAction(
          en ? 'Check once?' : '仅检查这一次？',
          en
              ? 'Ask GitHub for the latest release of $repo.'
              : '向 GitHub 查询 $repo 的最新公开版本。不会开启自动检查。',
          action: en ? 'Check' : '检查',
        )) {
      return en ? 'Cancelled' : '已取消检查';
    }
    if (!current() || (auto && !_automaticUpdates)) return '';
    try {
      final request = _releaseSession.requests.putIfAbsent(
        repo,
        () => _fetchRelease(repo, once),
      );
      final release = await request;
      if (!current()) return '';
      if (!newerVersion(release.version, appVersion)) {
        return en ? 'Up to date' : '已是最新版本';
      }
      if (!auto &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(_presentRelease(release));
      }
      return '';
    } on ServiceCancelled {
      return '';
    } catch (_) {
      if (repo == projectRepo) {
        return en ? 'Check failed. Try the mirror below.' : '检查失败，可用下方国内镜像';
      }
      return en ? 'Check your connection and repository' : '请检查网络或仓库地址';
    }
  }
}
