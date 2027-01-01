import 'dart:async' show Completer;
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'backup_vault.dart';
import 'book.dart';
import 'period.dart';

part 'migration.dart';

const _maxBytes = 64 * 1024 * 1024;
const _maxDepth = 24;

enum LibraryFault { settings, book, storage }

/// Which part of the latest save did not reach disk.
enum WriteStage { book, settings, backup }

/// The wallet separates cards from loans and advances, including in previews.
class BookInventory {
  BookInventory(LedgerBook b)
    : records = b.records.length,
      plans = b.plans.length,
      accounts = b.usable.length,
      relations = b.activeAccounts.where((a) => a.type.receivableOrDebt).length,
      archived = b.accounts.where((a) => a.archived).length;

  final int records, plans, accounts, relations, archived;
}

class BackupPoint {
  const BackupPoint(
    this.name,
    this.savedAt,
    this.count,
    this.bytes, {
    this.encrypted = false,
  });
  final bool encrypted;
  final String name;
  final DateTime savedAt;
  final int? count;
  final int bytes;
  bool get automatic => name.startsWith('auto-');
  bool get manual => name.startsWith('manual-');
}

// Only immutable Entry references are kept until the queued task runs.
// Mutable fields (including nested draft and option maps) are captured on the
// caller's turn. The worker has no reference to the live Library or widget tree.
typedef _EncodedBook = ({String local, String portable});

class _BookSnapshot {
  _BookSnapshot(LedgerBook b, {bool privateFields = true})
    : epoch = today,
      header = encodeBook(b, deferRecords: true),
      rows = b.records.values.toList(growable: false),
      plans = b.plans.values.toList(growable: false),
      localFields = privateFields
          ? jsonEncode({
              'options': b.options,
              if (b.draft != null) 'draft': b.draft,
            })
          : '{}';
  final DateTime epoch;
  final Json header;
  final Entries rows, plans;
  final String localFields;

  _EncodedBook _build() {
    final prior = today;
    try {
      setBookDay(epoch);
      validateBookSnapshot(header, rows, plans);
      if (localFields != '{}') {
        Library._readLocal(Library._readObject(localFields), null);
      }
      final dates = <int, String>{};
      encodePostings(header, rows, dates: dates);
      header['plans'] = [for (final e in plans) encodeEntry(e, dates: dates)];
      final portable = jsonEncode(header);
      final local = localFields == '{}'
          ? portable
          : '${portable.substring(0, portable.length - 1)},${localFields.substring(1)}';
      return (local: local, portable: portable);
    } finally {
      setBookDay(prior);
    }
  }

  Future<_EncodedBook> encode() async {
    if (rows.length + plans.length < 250 &&
        localFields.length < 8192 &&
        (header['accounts'] as List).length < 40 &&
        header['titleMarks'] == null &&
        !(header['categories'] as List).any((a) => a['emblem'] != null) &&
        !(header['accounts'] as List).any(
          (a) => a['emblem'] != null || a['cardImage'] != null,
        )) {
      return _build();
    }
    return Isolate.run(_build);
  }
}

class Library {
  Library(this.root, {DateTime Function()? clock, this.vault})
    : followsSampleClock = false,
      _clock = clock ?? DateTime.now;

  // The two device ledgers share a calendar, never their files or balances.
  // Replay tools can still open the reference day with the ordinary constructor.
  Library.onDevice(this.root, {DateTime Function()? clock, this.vault})
    : followsSampleClock = true,
      _clock = clock ?? DateTime.now;
  final BackupVault? vault;
  bool _backup(String key) =>
      key.startsWith('manual-') ||
      key.startsWith('before-') ||
      key.startsWith('auto-');
  Future<bool> _sealed(File file) async => BackupVault.protected(
    await file.openRead(0, 5).fold<List<int>>([], (a, b) => a..addAll(b)),
  );

  final bool followsSampleClock;
  DateTime _epoch(bool sample, DateTime? when) =>
      sample && !followsSampleClock ? sampleDay : when ?? _clock();
  final Directory root;
  final DateTime Function() _clock;
  late LedgerBook sample;
  late LedgerBook personal;
  bool demo = true;
  bool failed = false;
  String? problem;
  LibraryFault? fault;
  WriteStage? failedStage;
  bool? brokenTarget;
  Json preferences = {};
  Future<void> _queue = Future<void>.value();
  bool _ready = false;
  int _pendingFull = 0;
  bool _retryFull = false;
  bool _switching = false;
  bool _rollingDay = false;
  Completer<bool>? _lateEdits;
  bool _autoLoaded = false;
  String? _lastAuto;
  String? _lastAutoName;
  LedgerBook get book => demo ? sample : personal;
  bool get switching => _switching;
  static String _name(bool sample) => sample ? 'demo' : 'personal';
  static String _before(bool sample) =>
      sample ? 'before-sample' : 'before-import';
  static String _manual(bool sample) =>
      sample ? 'manual-sample' : 'manual-personal';
  File _path(String name) => File('${root.path}/$name.json');

  // A worker only receives an immutable encoded snapshot and a staging
  // path. Never send an open Library, callbacks or the published path.
  // UTF-8 conversion and verification of a multi-megabyte backup must not
  // interrupt scrolling after a successful entry.
  static Future<void> _stageLarge(String path, String text, bool verify) =>
      Isolate.run(() {
        final bytes = utf8.encode(text);
        if (bytes.length > _maxBytes) {
          throw const FormatException('账本超过 64 MB');
        }
        final staging = File(path);
        staging.writeAsBytesSync(bytes, flush: true);
        if (verify && staging.readAsStringSync() != text) {
          throw const FileSystemException('写入校验失败');
        }
      }, debugName: 'ledger-stage');

  // Commit one fully flushed file at a time in the destination directory.
  // A failed staging write must not truncate the working book or snapshot.
  Future<void> _write(
    String name,
    String text, {
    bool verify = false,
    bool Function()? unchanged,
    DateTime? modified,
  }) async {
    final finalFile = _path(name);
    final staging = _path('$name.next');
    if (text.length > _maxBytes) {
      throw const FormatException('账本超过 64 MB');
    }
    try {
      if (vault != null && _backup(name)) {
        await vault!.write(staging, name, text);
      } else if (text.length >= 256 * 1024) {
        await _stageLarge(staging.path, text, verify);
      } else {
        await staging.writeAsBytes(utf8.encode(text), flush: true);
        if (verify && await staging.readAsString() != text) {
          throw const FileSystemException('写入校验失败');
        }
      }
      if (modified != null) await staging.setLastModified(modified);
      if (unchanged != null && !unchanged()) {
        throw const FileSystemException('账本已更新');
      }
      await staging.rename(finalFile.path);
    } catch (_) {
      try {
        if (await staging.exists()) {
          await staging.delete();
        }
      } on FileSystemException {
        /* Retry replaces this staging file. */
      }
      rethrow;
    }
  }

  // Limit nesting before calling jsonDecode, including ignored fields.
  // Escaped quotes and brackets inside notes do not affect the depth.
  static Json _readObject(String text) {
    if (text.length > _maxBytes ||
        text.length > _maxBytes ~/ 3 && utf8.encode(text).length > _maxBytes) {
      throw const FormatException('备份超过 64 MB');
    }
    var depth = 0, quoted = false;
    for (int i = 0; i < text.length; i++) {
      final c = text.codeUnitAt(i);
      if (quoted && c == 92) {
        i++;
        continue;
      }
      if (c == 34) {
        quoted = !quoted;
        continue;
      }
      if (quoted) continue;
      if (c == 91 || c == 123) {
        if (++depth > _maxDepth) {
          throw const FormatException('备份结构异常');
        }
      } else if (c == 93 || c == 125) {
        depth--;
      }
    }
    final obj = jsonDecode(text);
    if (obj is! Json) {
      throw const FormatException('文件格式无效');
    }
    return obj;
  }

  // Foreign documents are accepted only through an explicit file import.
  // Auto recovery, internal files and saved snapshots remain Ledger-only.
  static Future<ImportPreview> importPreview(
    String text, {
    DateTime? date,
    ImportedPictureDecoder? decodePicture,
  }) async {
    final epoch = date ?? today;
    final result = await Isolate.run(() {
      setBookDay(epoch);
      return _inspectExport(text);
    });
    await result._attachPictures(decodePicture);
    return result;
  }

  static LedgerBook preview(String text) => decodeBook(_readObject(text));
  static String export(LedgerBook book) => jsonEncode(encodeBook(book));
  static Future<String> exportChecked(LedgerBook book) async =>
      (await _BookSnapshot(book, privateFields: false).encode()).portable;

  // Keep large imports off the animation thread. The worker must use the
  // caller's civil-day epoch, never the isolate's initial demonstration day.
  static Future<LedgerBook> readPreview(
    String text, {
    bool local = false,
    DateTime? date,
  }) async {
    final epoch = date ?? today;
    if (text.length < 128 * 1024) {
      return _onDay(epoch, () => _decode(text, local));
    }
    return Isolate.run(() {
      setBookDay(epoch);
      return _decode(text, local);
    });
  }

  // A target ledger can use another day anchor. Do not expose its epoch to
  // the active view or a concurrently queued write while any I/O is pending.
  static T _onDay<T>(DateTime epoch, T Function() run) {
    final prior = today;
    try {
      setBookDay(epoch);
      return run();
    } finally {
      setBookDay(prior);
    }
  }

  static LedgerBook _decode(String text, bool local) {
    final obj = _readObject(text);
    final b = decodeBook(obj);
    if (local) _readLocal(obj, b);
    return b;
  }

  static void _readLocal(Json obj, LedgerBook? b) {
    final options = obj['options'], draft = obj['draft'];
    if (options != null && options is! Json ||
        draft != null && draft is! Json) {
      throw const FormatException('本机数据无效');
    }
    if (options is Json) {
      if (options['autoFrom'] != null &&
          (options['autoFrom'] is! String ||
              parseDate(options['autoFrom']) == null)) {
        throw const FormatException('自动记账日期无效');
      }
      for (final e in options.entries) {
        final v = e.value;
        if ((e.key == 'postDue' && v is! bool) ||
            (e.key == 'recent' && v is! String) ||
            ((e.key.startsWith('issue.') || e.key.startsWith('success.')) &&
                v != null &&
                v is! String) ||
            (e.key == 'questions' &&
                (v is! List || v.any((item) => item is! Json)))) {
          throw const FormatException('本机账本设置无效');
        }
      }
      if (b != null) {
        for (final e in options.entries) {
          // Older local books stored the template merchant in options.
          // An embedded template field takes precedence on newer files.
          if (e.key.startsWith('quick.shop.')) {
            if (e.value is String &&
                (e.value as String).length <= 140 &&
                b.templates.any((t) => e.key == 'quick.shop.${t.entry.id}')) {
              b.options.putIfAbsent(e.key, () => e.value);
            }
          } else {
            b.options[e.key] = e.value;
          }
        }
      }
    }
    if (draft is Json) {
      if (draft.containsKey('dealRate')) DealRate.read(draft['dealRate']);
      for (final entry in draft.entries) {
        final valid = switch (entry.key) {
          'plan' || 'auto' || 'remind' => entry.value is bool,
          'fixedReceipt' || 'excludeBudget' => entry.value is bool,
          'unit' =>
            entry.value is String && currencies.containsKey(entry.value),
          'fee' || 'lead' || 'limit' => entry.value is int,
          'everyDays' =>
            entry.value is int &&
                entry.value > 0 &&
                entry.value <= 9999 &&
                draft['cycle'] == Repeat.daily.name,
          'title' ||
          'note' ||
          'amount' ||
          'flow' ||
          'cycle' ||
          'date' ||
          'time' ||
          'source' ||
          'target' ||
          'category' ||
          'received' => entry.value is String,
          _ => true,
        };
        if (!valid) {
          throw const FormatException('草稿字段无效');
        }
      }
      b?.draft = draft;
    }
  }

  Future<String> _read(String name) async {
    final file = _path(name);
    if (_backup(name) && await _sealed(file)) {
      if (vault == null) throw const FormatException('需要原设备的备份密钥');
      return vault!.read(file, name);
    }
    if (await file.length() > _maxBytes) {
      throw const FormatException('文件超过 64 MB');
    }
    return file.readAsString();
  }

  // The demo has several years of entries. Build it off the UI isolate and
  // pin its clock without moving the ledger currently shown on screen.
  static Future<LedgerBook> newSample(DateTime epoch) => Isolate.run(() {
    setBookDay(epoch);
    return LedgerBook.showcase(extended: true);
  });

  Future<LedgerBook> _readBook(bool target, {DateTime? date}) async {
    final epoch = date ?? _epoch(target, today);
    final key = _name(target);
    if (!await _path(key).exists()) {
      if (preferences['saved.$key'] == true ||
          !target && preferences['demo'] == false ||
          await _path('$key.next').exists() ||
          (await _names(target)).isNotEmpty) {
        throw const FormatException('账本文件缺失');
      }
      if (target && followsSampleClock) return newSample(epoch);
      return _onDay(
        epoch,
        () => target ? LedgerBook.showcase() : LedgerBook.blank(),
      );
    }
    final b = await readPreview(await _read(key), local: true, date: epoch);
    if (b.demo != target) {
      throw const FormatException('账本类型不一致');
    }
    return b;
  }

  Future<void> open({DateTime? now, bool? target}) async {
    await flush();
    _ready = false;
    failed = false;
    failedStage = null;
    problem = null;
    brokenTarget = null;
    fault = LibraryFault.storage;
    await root.create(recursive: true);
    fault = LibraryFault.settings;
    final settings = _path('preferences');
    if (await settings.exists()) {
      preferences = _readObject(await _read('preferences'));
      for (final key in [
        'demo',
        'backup',
        'hidden',
        'saved.demo',
        'saved.personal',
        'dockLabels',
        'film',
        'haptics',
        'reduced',
      ]) {
        if (preferences.containsKey(key) && preferences[key] is! bool) {
          throw const FormatException('设置格式无效');
        }
      }
      for (final key in [
        'favorite',
        'releaseRepo',
        'releaseVersion',
        'customRoot',
        'customName',
      ]) {
        if (preferences[key] != null && preferences[key] is! String) {
          throw const FormatException('设置格式无效');
        }
      }
    } else {
      if (await _path('personal').exists() ||
          await _path('preferences.next').exists()) {
        throw const FormatException('找不到原设置');
      }
      preferences = {};
    }
    demo = target ?? preferences['demo'] ?? true;
    setBookDay(_epoch(demo, now));
    fault = LibraryFault.book;
    final loaded = await _readBook(demo);
    _accept(loaded);
  }

  void _accept(LedgerBook b) {
    if (b.demo) {
      sample = b;
    } else {
      personal = b;
    }
    demo = b.demo;
    fault = null;
    failed = false;
    failedStage = null;
    problem = null;
    _ready = true;
    _retryFull = false;
    _autoLoaded = false;
    _lastAuto = null;
    _lastAutoName = null;
  }

  Future<bool> _enqueue(
    Future<void> Function() write, {
    bool full = false,
    WriteStage Function()? phase,
  }) {
    final task = _queue.then((_) => write());
    final result = task.then(
      (_) {
        if (full) {
          _retryFull = false;
        }
        failed = _retryFull;
        if (!failed) {
          failedStage = null;
          problem = null;
        }
        return true;
      },
      onError: (Object error) {
        if (full) {
          _retryFull = true;
        }
        failed = true;
        failedStage = phase?.call();
        problem = error is FormatException ? error.message : '保存失败，请检查存储空间后重试';
        return false;
      },
    );
    _queue = result.then((_) {});
    return result;
  }

  Future<void> flush() async {
    final pending = _lateEdits;
    if (pending != null) await pending.future;
    await _queue;
  }

  static String _local(LedgerBook b, {bool fallback = false}) => jsonEncode({
    ...encodeBook(b),
    // A rollback may restore the pre-import draft, but must not resurrect
    // a deleted conversation or credentials. Exports and auto copies omit both.
    if (!fallback) 'options': b.options,
    if (b.draft != null) 'draft': b.draft,
  });
  String _prefs(bool target, {required bool exists}) => jsonEncode({
    ...preferences,
    'demo': target,
    if (exists) 'saved.${_name(target)}': true,
  });

  // Opening the personal book directly (e.g. during recovery) can bypass
  // changeBook's initial write. Never publish a reference to a missing book,
  // or a personal book without the settings needed to reopen it.
  bool get _needsPersonalSave => !demo && preferences['saved.personal'] != true;

  // Capture the state synchronously. Queued work can finish after further
  // edits, a book switch or an import; it may never write into another book.
  Future<bool> save({bool prefsOnly = false}) {
    // A clock tick can coincide with tapping Save. Keep the old epoch alive
    // and commit the latest book (including drafts) before retrying the date.
    // Explicit imports and ledger switches keep their own exclusion rules.
    if (_rollingDay) return (_lateEdits ??= Completer<bool>()).future;
    if (!_ready || _switching) {
      return Future.value(false);
    }
    final b = book;
    final full =
        !prefsOnly || _retryFull || _pendingFull > 0 || _needsPersonalSave;
    final target = demo;
    final key = _name(target);
    final auto = full && !target && preferences['backup'] == true;
    final when = _clock();
    late String prefs;
    _BookSnapshot? snapshot;
    try {
      prefs = _prefs(target, exists: full);
      if (full) snapshot = _BookSnapshot(b);
    } catch (_) {
      failed = true;
      _retryFull = true;
      failedStage = full ? WriteStage.book : WriteStage.settings;
      problem = '账本编码失败，原文件已保留';
      return Future.value(false);
    }
    if (full) _pendingFull++;
    var phase = full ? WriteStage.book : WriteStage.settings;
    return _enqueue(
      () async {
        if (!identical(book, b)) {
          return;
        }
        final data = await snapshot?.encode();
        if (data != null) {
          await _write(key, data.local);
        }
        phase = WriteStage.settings;
        await _write('preferences', prefs);
        if (data != null) preferences['saved.$key'] = true;
        if (auto && data != null) {
          phase = WriteStage.backup;
          await _automatic(data.portable, when);
        }
      },
      full: full,
      phase: () => phase,
    ).whenComplete(() {
      if (full) _pendingFull--;
    });
  }

  // Treat midnight like an atomic book switch. The old day remains active
  // if writing fails, a form opens during I/O, or a newer edit intervenes.
  Future<bool> advanceDay({DateTime? now, bool Function()? canApply}) async {
    if (!_ready || _switching || demo && !followsSampleClock) return false;
    final current = now ?? _clock();
    if (dayOffset(current) == 0) return true;
    final old = book, revision = book.revision;
    final task = save();
    _switching = _rollingDay = true;
    try {
      if (!await task) return false;
      final loaded = await _readBook(demo, date: current);
      if (_lateEdits != null ||
          old.revision != revision ||
          !identical(old, book) ||
          canApply != null && !canApply()) {
        return false;
      }
      setBookDay(current);
      _accept(loaded);
      return true;
    } catch (_) {
      failed = _retryFull = true;
      failedStage = WriteStage.book;
      problem = '切换日期失败，已保留原账本';
      return false;
    } finally {
      _switching = _rollingDay = false;
      final edits = _lateEdits;
      _lateEdits = null;
      if (edits != null) {
        // Snapshot synchronously so a new day or book cannot supersede it.
        edits.complete(identical(old, book) ? save() : false);
      }
    }
  }

  Future<bool> changeBook(bool target, {DateTime? clock}) async {
    if (!_ready || _switching) {
      return false;
    }
    if (target == demo) return true;
    brokenTarget = null;
    final task = save();
    _switching = true;
    final epoch = _epoch(target, clock);
    final original = book, revision = book.revision;
    bool unchanged() =>
        identical(original, book) && original.revision == revision;
    try {
      if (!await task || !unchanged()) return false;
      late LedgerBook loaded;
      try {
        loaded = await _readBook(target, date: epoch);
      } catch (_) {
        brokenTarget = target;
        rethrow;
      }
      final name = _name(target);
      if (!await _path(name).exists()) {
        final captured = _onDay(epoch, () => _BookSnapshot(loaded));
        await _write(
          name,
          (await captured.encode()).local,
          verify: true,
          unchanged: unchanged,
        );
      }
      await _write(
        'preferences',
        _prefs(target, exists: true),
        verify: true,
        unchanged: unchanged,
      );
      setBookDay(epoch);
      preferences['saved.$name'] = true;
      preferences['demo'] = target;
      _accept(loaded);
      return true;
    } catch (_) {
      return false;
    } finally {
      _switching = false;
    }
  }

  static final _dated = RegExp(r'^auto-(\d{4}-\d{2}-\d{2})$');
  static final _index = RegExp(r'"recordCount":(\d+)');

  Future<List<String>> _names(bool target, {bool automatic = false}) async {
    if (target && automatic) {
      return [];
    }
    final before = _before(target), manual = _manual(target);
    final older = RegExp('^$before-[0-9]{12,20}\$');
    final chosen = RegExp('^$manual-[0-9]{12,20}\$');
    final manualList = <String>[], prior = <String>[], dates = <String>[];
    await for (final item in root.list(followLinks: false)) {
      if (item is! File) continue;
      final file = item.uri.pathSegments.last;
      if (!file.endsWith('.json')) continue;
      final name = file.substring(0, file.length - 5);
      if (!automatic && chosen.hasMatch(name)) {
        manualList.add(name);
      } else if (!automatic && (name == before || older.hasMatch(name))) {
        prior.add(name);
      } else if (!target &&
          _dated.hasMatch(name) &&
          parseDate(name.substring(5)) != null) {
        dates.add(name);
      }
    }
    int newest(String a, String b) => b.compareTo(a);
    manualList.sort(newest);
    prior.sort(
      (a, b) => a == before
          ? -1
          : b == before
          ? 1
          : newest(a, b),
    );
    dates.sort(newest);
    return [...manualList, ...prior, ...dates];
  }

  Future<List<String>> restores({bool automatic = false}) =>
      _names(demo, automatic: automatic);

  Future<List<BackupPoint>> points() async {
    final list = <BackupPoint>[];
    for (final key in await restores()) {
      final file = _path(key);
      try {
        final stat = await file.stat();
        if (stat.type != FileSystemEntityType.file) continue;
        // No need to parse an entire ledger for each listing. Count metadata
        // is only a hint; every selected snapshot is validated in full.
        final prefix = await file
            .openRead(0, math.min(stat.size, 128))
            .fold<List<int>>([], (a, b) => a..addAll(b));
        final header = BackupVault.protected(prefix)
            ? ''
            : utf8.decode(prefix, allowMalformed: true);
        final count = int.tryParse(_index.firstMatch(header)?.group(1) ?? '');
        list.add(
          BackupPoint(
            key,
            stat.modified,
            count,
            stat.size,
            encrypted: BackupVault.protected(prefix),
          ),
        );
      } on FileSystemException {
        // If a rotation completed during this pass, omit the stale row.
      }
    }
    return list;
  }

  Future<LedgerBook> restorePreview(String name) async {
    if (!(await restores()).contains(name)) {
      throw const FormatException('没有此恢复点');
    }
    final text = await _read(name);
    final b = await readPreview(text, local: name.startsWith('before-'));
    if (b.demo != demo) {
      throw const FormatException('账本类型不一致');
    }
    // Older undo files can carry a full local header. A rollback may recover
    // the draft and template merchants, never deleted chats or device grants.
    b.options.removeWhere((key, _) => !key.startsWith('quick.shop.'));
    return b;
  }

  // Most recent seven calendar days, then one per previous week for
  // four weeks, then one per calendar month through six months ago.
  // The newest backup and all future dates survive a device clock rollback.
  static Set<String> retained(Iterable<String> names, DateTime now) {
    final list =
        names
            .where(
              (n) => _dated.hasMatch(n) && parseDate(n.substring(5)) != null,
            )
            .toList()
          ..sort((a, b) => b.compareTo(a));
    final keep = <String>{if (list.isNotEmpty) list.first};
    final seen = <String>{};
    final current = DateTime.utc(now.year, now.month, now.day);
    final cutoff = DateTime.utc(
      now.year,
      now.month - 6,
      math.min(now.day, DateTime.utc(now.year, now.month - 5, 0).day),
    );
    for (final n in list) {
      final date = DateTime.parse('${n.substring(5)}T00:00:00Z');
      final age = current.difference(date).inDays;
      if (date.isBefore(cutoff)) continue;
      if (age < 7) {
        keep.add(n);
      } else {
        final bucket = age < 35
            ? 'w${stamp(date.subtract(Duration(days: date.weekday - 1)))}'
            : 'm${date.year}-${date.month}';
        if (seen.add(bucket)) {
          keep.add(n);
        }
      }
    }
    return keep;
  }

  static final _next = RegExp(r'"next":\d+,');
  // Advancing the ID counter alone is not a new backup. Both arguments
  // are our canonical exports. Compare the short header first so an
  // ordinary posting never makes a second copy of the entire journal.
  static bool _sameContent(String a, String b) {
    if (a == b) return true;
    final left = _next.firstMatch(a), right = _next.firstMatch(b);
    if (left == null ||
        right == null ||
        left.start != right.start ||
        left.group(0) == right.group(0) ||
        a.length - left.end != b.length - right.end ||
        !a.startsWith(b.substring(0, right.start))) {
      return false;
    }
    return a.startsWith(b.substring(right.end), left.end);
  }

  Future<void> _automatic(String copy, DateTime now) async {
    if (!_autoLoaded) {
      final names = await _names(false, automatic: true);
      if (names.isEmpty) {
        _lastAuto = null;
        _lastAutoName = null;
      } else {
        final latest = names.first;
        try {
          final text = await _read(latest);
          // Private fields in older app-local snapshots cannot trigger
          // a new backup for the same ledger.
          final portable = await readPreview(text);
          if (portable.demo) {
            throw const FormatException('示例不能作为个人备份');
          }
          _lastAuto = await exportChecked(portable);
          _lastAutoName = latest;
        } on FormatException {
          _lastAuto = null;
          _lastAutoName = null;
        }
      }
      _autoLoaded = true;
    }
    if (_lastAuto == null && _sameContent(copy, export(LedgerBook.blank()))) {
      return;
    }
    if (_lastAuto != null &&
        _sameContent(copy, _lastAuto!) &&
        _lastAutoName != null &&
        await _path(_lastAutoName!).exists()) {
      return;
    }
    final name = 'auto-${stamp(now)}';
    await _write(name, copy, verify: true);
    final names = await _names(false, automatic: true);
    final keep = retained(names, now);
    // Never touch explicit recovery points or files outside the auto set.
    for (final old in names) {
      if (!keep.contains(old)) {
        await _path(old).delete();
      }
    }
    _lastAuto = copy;
    _lastAutoName = name;
  }

  Future<String> _unique(String prefix) async {
    int stamp = _clock().microsecondsSinceEpoch;
    while (await _path('$prefix-$stamp').exists()) {
      stamp++;
    }
    return '$prefix-$stamp';
  }

  // Only validated, known recovery points are eligible. Each conversion occupies
  // one queue slot so foreground edits can interleave between older snapshots.
  Future<bool> protectBackups() async {
    if (vault == null || !_ready) return true;
    var complete = true;
    for (final target in [false, true]) {
      for (final name in await _names(target)) {
        final file = _path(name);
        if (await _sealed(file)) continue;
        final task = _queue.then((_) async {
          if (!await file.exists() || await _sealed(file)) return;
          final saved = await file.lastModified();
          final text = await _read(name);
          final preview = await readPreview(
            text,
            local: name.startsWith('before-'),
          );
          if (preview.demo != target) throw const FormatException('备份类型不一致');
          await _write(name, text, verify: true, modified: saved);
        });
        _queue = task.catchError((Object _) {
          complete = false;
        });
        await _queue;
      }
    }
    return complete;
  }

  Future<bool> createPoint() {
    if (!_ready || _switching) return Future.value(false);
    final b = book;
    final data = _BookSnapshot(b);
    final initial = _needsPersonalSave ? save() : null;
    return _enqueue(() async {
      if (initial != null && !await initial) {
        throw const FileSystemException('主账本未保存');
      }
      final copy = await data.encode();
      // A pristine sample may still only exist in memory. Publishing a restore
      // point first would make the next launch treat the master file as missing.
      final primary = _name(b.demo);
      if (!await _path(primary).exists()) {
        if (preferences['saved.$primary'] == true) {
          throw const FormatException('主账本缺失');
        }
        await _write(primary, copy.local, verify: true);
      }
      await _write(await _unique(_manual(b.demo)), copy.portable, verify: true);
    });
  }

  Future<bool> deletePoint(String name) {
    if (!_ready || _switching) return Future.value(false);
    final target = demo;
    return _enqueue(() async {
      if (!(await _names(target)).contains(name)) {
        throw const FormatException('恢复点不存在');
      }
      await _path(name).delete();
      _autoLoaded = false;
      _lastAuto = null;
      _lastAutoName = null;
    });
  }

  Future<void> _safetyCopy(String contents) async {
    final key = _before(demo);
    final previous = _path(key);
    if (await previous.exists()) {
      final text = await _read(key);
      if (text == contents) return;
      // Preserve the previous undo point across repeated imports. Snapshot
      // rotation is independent of the daily/weekly/monthly calendar.
      final saved = await previous.lastModified();
      final rolled = await _unique(key);
      await _write(rolled, text, verify: true, modified: saved);
    }
    await _write(key, contents, verify: true);
  }

  // Preview an inactive target without changing the civil clock or activating it.
  Future<BookInventory> sizeOf(bool target) async =>
      BookInventory(target == demo ? book : await _readBook(target));

  // A legacy sample is never upgraded on load. Work on a local copy (including
  // drafts and settings) and use the same rollback path as an explicit import.
  Future<bool> fillSampleHistory() async {
    if (!_ready || _switching || !demo || !book.canFillSampleHistory) {
      return false;
    }
    final source = book, revision = source.revision;
    try {
      final copy = await readPreview(_local(source), local: true);
      if (!identical(source, book) ||
          source.revision != revision ||
          !demo ||
          !copy.fillSampleHistory()) {
        return false;
      }
      return await replace(copy);
    } catch (_) {
      return false;
    }
  }

  Future<bool> replace(
    LedgerBook replacement, {
    bool allowSampleImport = false,
  }) async {
    final explicitSample = allowSampleImport && replacement.demo && !demo;
    if (!_ready || _switching || replacement.demo != demo && !explicitSample) {
      return false;
    }
    final old = book, revision = book.revision;
    final initial = _needsPersonalSave ? save() : null;
    _switching = true;
    try {
      if (initial != null && !await initial) return false;
      await flush();
      final contents = explicitSample
          ? jsonEncode({...encodeBook(replacement), 'demo': false})
          : _local(replacement);
      final checked = await readPreview(contents, local: true);
      if (checked.demo != demo ||
          export(checked) !=
              (explicitSample ? contents : export(replacement))) {
        return false;
      }
      final rollback = _local(old, fallback: true);
      await readPreview(rollback, local: true);
      await _safetyCopy(rollback);
      await _write(
        _name(demo),
        contents,
        verify: true,
        unchanged: () => identical(old, book) && old.revision == revision,
      );
      _accept(checked);
      // The replacement is already committed. Failure to rotate old
      // snapshots is not a failure to replace and must not cause a second import.
      try {
        if (!demo && preferences['backup'] == true) {
          await _automatic(export(checked), _clock());
        }
        final versions = (await restores()).where(
          (n) => n.startsWith('${_before(demo)}-'),
        );
        for (final name in versions.skip(4)) {
          await _path(name).delete();
        }
      } catch (_) {
        problem = '恢复成功，本机备份未能更新';
      }
      return true;
    } catch (_) {
      problem = '未能完整保存恢复点和账本，原账本未更改';
      return false;
    } finally {
      _switching = false;
    }
  }

  // Startup repair only. Never use the untrusted book to create a
  // replacement. Keep a byte-for-byte quarantine copy, outside all rotation.
  Future<void> _preserve(String name) async {
    final file = _path(name);
    if (!await file.exists()) return;
    final backup = _path(await _unique('damaged-$name'));
    await file.copy(backup.path);
    if (await file.length() != await backup.length()) {
      throw const FileSystemException('原文件未能完整保留');
    }
  }

  Future<bool> recover(LedgerBook replacement) async {
    if (fault != LibraryFault.book ||
        _ready ||
        _switching ||
        replacement.demo != demo) {
      return false;
    }
    _switching = true;
    try {
      final contents = _local(replacement);
      final b = await readPreview(contents, local: true);
      if (b.demo != demo || export(b) != export(replacement)) return false;
      final key = _name(demo);
      await _preserve(key);
      await _write(key, contents, verify: true);
      _accept(b);
      return true;
    } catch (_) {
      return false;
    } finally {
      _switching = false;
    }
  }

  Future<bool> recoverPreferences({required bool target}) async {
    if (fault != LibraryFault.settings || _ready || _switching) {
      return false;
    }
    _switching = true;
    try {
      await _preserve('preferences');
      // Reset local settings conservatively: no online requests or restored
      // AI access, and no balance shown until the user opts back in.
      await _write(
        'preferences',
        jsonEncode({
          'demo': target,
          'hidden': true,
          if (await _path('demo').exists()) 'saved.demo': true,
          if (await _path('personal').exists()) 'saved.personal': true,
        }),
        verify: true,
      );
      fault = null;
      return true;
    } catch (_) {
      return false;
    } finally {
      _switching = false;
    }
  }
}
