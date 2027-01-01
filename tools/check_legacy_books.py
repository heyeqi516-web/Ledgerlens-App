"""Exercise the original Dart exporters against the current importer offline.

Run from a checkout with the indicated snapshots and a Dart SDK on PATH.
Only run with trusted local refs, since this executes their ledger models.
"""
import io
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
# These are trusted, known source snapshots. Shallow clones may lack them.
DEFAULT_VERSIONS = ("v1.0.0", "v1.0.1", "9281016", "v1.1.0", "v1.1.1")
VERSIONS = (*DEFAULT_VERSIONS, "ae54ef1", "9b7ddee", "e17bd71")
# 1.0.2+37 has no release tag. Pin the baseline from docs/review-1.0.2.md.
BASELINE_102 = "92810166692303f7c230fa87ed93a2b01f21f27e"
EXPORT = r"""
Future<LedgerBook> openBook(List<String> args) async {
  final b = LedgerBook.showcase();
  File(args.first).writeAsStringSync(await Library.exportChecked(b));
  return b;
}
"""
CURRENT = r"""
Future<LedgerBook> openBook(List<String> args) async {
  final dir = Directory('device');
  final store = Library(dir, clock: () => DateTime(2026, 12, 29));
  await store.open();
  final text = File(args.first).readAsStringSync();
  final imported = (await Library.importPreview(text)).book;
  if (args.length == 2) {
    if (!await store.replace(imported)) throw StateError('Import failed');
    File(args.last).writeAsStringSync(await Library.exportChecked(store.book));
  } else if (Library.export(store.book) != Library.export(imported)) {
    throw StateError('Cold restart differs from re-importing the new export');
  }
  return store.book;
}
"""
DART = r"""
import 'dart:convert';
import 'dart:io';
import 'lib/book.dart';
import 'lib/storage.dart';

Future<void> main(List<String> args) async {
  setBookDay(DateTime(2026, 12, 29));
  final b = await openBook(args);
  final encoded = encodeBook(b);
  List<Object> rows(Iterable<Entry> source) => [
    for (final e in source.toList()..sort((a,b) => a.id.compareTo(b.id)))
      [e.id,e.fen,e.raw,e.received,e.unit,e.targetUnit,e.account,e.to,e.day,
       e.time,e.flow.name,e.intent.name,e.title,e.categoryId,e.repeat.name,
       e.everyDays,e.note,e.excludeBudget,e.occurrence,e.link,e.paused]
  ];
  print(jsonEncode({
    'settings':[b.budget,b.weekBudget,b.weekStart,b.statementDay,b.base],
    'accounts': [for (final a in b.accounts)
      [a.id,a.name,a.type.name,a.unit,a.opening,a.tail,a.style,a.icon,
       a.emblem,a.archived,a.limit,a.dueDay,a.included,a.track,b.balance(a.id)]],
    'issuerFields':[for (final a in encoded['accounts'])
      [a['id'],a.containsKey('bank'),a['bank'],a['network'],a['cardImage']]],
    'records':rows(b.records.values),'plans':rows(b.plans.values)
  }));
}
"""


def check(version: str, dart: str) -> None:
    if version not in VERSIONS:
        sys.exit(f"Unknown snapshot {version}")
    ref = BASELINE_102 if version == "9281016" else version
    with TemporaryDirectory(prefix="ledger-compat-") as directory:
        tmp = Path(directory)
        raw = subprocess.check_output(
            ["git", "archive", "--format=tar", ref, "lib"], cwd=ROOT / "app"
        )
        with tarfile.open(fileobj=io.BytesIO(raw)) as archive:
            archive.extractall(tmp, filter="data")
        script = tmp / "check.dart"
        script.write_text(DART + EXPORT, encoding="utf-8")

        def snapshot(*args):
            return json.loads(subprocess.check_output(
                [dart, "--disable-dart-dev", script, *args], cwd=tmp
            ))

        legacy = snapshot("old.json")
        # Resolve the current library via a file URI. The old tree stays isolated.
        current_lib = (ROOT / "app" / "lib").as_uri()
        script.write_text(DART.replace("'lib/", f"'{current_lib}/") + CURRENT, encoding="utf-8")
        imported = snapshot("old.json", "roundtrip.json")
        restored = snapshot("roundtrip.json")
        for stage, book in (("upgrade", imported), ("reopen", restored)):
            for key, value in legacy.items():
                if book[key] != value:
                    raise RuntimeError(f"{version} {stage} mismatch in {key}")
        # Also compare fields that predate the current UI but are not exposed
        # on every version's model, e.g. issuer details or settlement currency.
        old, new = (json.loads((tmp / name).read_text(encoding="utf-8"))
                    for name in ("old.json", "roundtrip.json"))
        changed = sorted(k for k in old.keys() | new.keys()
                         if k not in old or k not in new or old[k] != new[k])
        if changed:
            raise RuntimeError(f"{version} re-export differs in {changed}")
        counts = [f"{len(legacy[k])} {k}" for k in ("accounts", "records", "plans")]
        print(version, *counts, "OK", flush=True)


if __name__ == "__main__":
    executable = shutil.which("dart")
    if not executable:
        sys.exit("Dart SDK not found")
    for tag in sys.argv[1:] or DEFAULT_VERSIONS:
        check(tag, executable)
