"""Export a clean Ledger repository or the matching APK source archive. No publishing."""
import argparse
import gzip
import hashlib
import io
import re
import subprocess
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
ANDROID_ASSETS = 'app/android/app/src/main/assets/'
# RapidAI/RapidOCR v3.10.0, PP-OCRv6 tiny. Pin the source and APK independently.
OCR_MODELS = {
    'ocr/det.onnx': 'f42c0fbd294d95eac1a550e131b277dac97462c8025fa4b6c3cec1b7894bd3d5',
    'ocr/rec.onnx': 'e16e242de5937ad92609223f19bc2aff3727ee40b095f996907c24749bad251b',
}
NATIVE_NOTICES = ('Apache-2.0.txt', 'ocr/NOTICE.txt',
                  'ONNXRuntime-LICENSE.txt', 'ONNXRuntime-ThirdPartyNotices.txt')
FILES = {
    'LICENSE', '.gitignore', '.gitattributes', '.github/workflows/ci.yml',
    'docs/build.md', 'docs/images/ledger.svg', 'docs/images/version.svg',
    'docs/images/android.svg', 'docs/images/flutter.svg', 'docs/images/license.svg',
    'docs/images/overview.png', 'docs/images/calendar.png', 'docs/images/report.png',
    'docs/images/entry.png', 'docs/images/wallet.png', 'docs/images/categories.png',
    'docs/images/voice.png', 'docs/images/receipts.png', 'docs/images/assistant.png',
    'tools/check_legacy_books.py',
    'PRIVACY.md', 'SECURITY.md', 'NOTICE.md', 'CHANGELOG.md',
    'tools/prepare_voice.py', 'app/android/app/proguard-rules.pro',
    *(ANDROID_ASSETS + name for name in (*OCR_MODELS, *NATIVE_NOTICES)),
    'app/assets/AGPL-3.0.txt', 'app/test/fixtures/ledger-0.9.5.json',
    'app/.metadata', 'app/.gitignore', 'app/pubspec.yaml', 'app/pubspec.lock',
    'app/analysis_options.yaml', 'app/mobile.ps1', 'app/assets/Lucide-LICENSE.txt',
    'app/tool/layout_review.dart',
    'app/tool/frame_probe.dart', 'app/tool/journey_probe.dart', 'app/tool/search_probe.dart',
    'app/android/.gitignore', 'app/android/build.gradle.kts',
    'app/android/app/build.gradle.kts', 'app/android/settings.gradle.kts',
    'app/android/gradle.properties', 'app/android/gradle/wrapper/gradle-wrapper.properties',
    'tools/ledger_phone.py', 'tools/ledger_mcp.py',
    'tools/test_ledger_phone.py', 'tools/test_ledger_mcp.py',
    'tools/prepare_source.py', 'app/android/app/src/main/assets/ledger-agent.md',
}
TREES = {
    'app/lib/': {'.dart'}, 'app/test/': {'.dart'},
    'app/shaders/': {'.frag'}, 'app/android/app/src/': {'.kt', '.xml'},
}


def include(name):
    if name == 'app/test/replay_flows.dart':  # internal recording harness
        return False
    if name in FILES:
        return True
    if re.fullmatch(r'app/android/app/src/main/res/mipmap-[a-z]+/ic_launcher\.png', name):
        return True
    return any(name.startswith(base) and Path(name).suffix in suffixes
               for base, suffixes in TREES.items())


def git(*args):
    return subprocess.check_output(['git', *args], cwd=ROOT)


def check_ocr(read, prefix):
    for name, digest in OCR_MODELS.items():
        if hashlib.sha256(read(prefix + name)).hexdigest() != digest:
            raise ValueError('Unexpected OCR model: ' + prefix + name)


def public_tree():
    revision = git('rev-parse', 'HEAD').decode().strip()
    pubspec = git('show', revision + ':app/pubspec.yaml')
    version = re.search(rb'(?m)^version: ([0-9.]+)\+', pubspec)[1].decode()
    guide = f'docs/experience-{version}.md'
    tracked = git('ls-tree', '-r', '--name-only', '-z', revision).decode().split('\0')
    # The distribution repository already has its own top-level README.
    if guide not in tracked:
        guide = 'README.md'
    selected = sorted(p for p in tracked if include(p) or p == guide)
    missing = (FILES | {guide}).difference(selected)
    if missing:
        raise ValueError(f'Missing committed sources: {sorted(missing)}')
    # Never include a working tree, phone dump, user icon cache or signing file.
    data = git('archive', '--format=zip', revision, '--', 'app', 'tools',
               guide, *(n for n in FILES if not n.startswith(('app/', 'tools/'))))
    with ZipFile(io.BytesIO(data)) as src:
        items = {name: src.read(name) for name in selected}
    check_ocr(items.__getitem__, ANDROID_ASSETS)
    if items['LICENSE'] != items['app/assets/AGPL-3.0.txt']:
        raise ValueError('Project license and APK asset must match')
    if guide != 'README.md':
        readme = items.pop(guide)
        for mark in (b'(', b'src="', b'href="'):
            readme = readme.replace(mark + b'../', mark)
        items['README.md'] = readme
    if b'docs/images/ledger.svg' not in items['README.md']:
        raise ValueError('Missing distribution README')
    return revision, version, items


def export_tree(folder):
    _, version, items = public_tree()
    folder.mkdir(parents=True, exist_ok=False)
    for name, data in items.items():
        path = folder / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
    print(f'Ledger {version}: {len(items)} tracked source files')


def check_native(bundle, items, expected):
    # A third-party library must not advertise an ABI without the app engine.
    libraries = {}
    for name in bundle.namelist():
        if name.startswith('lib/') and name.endswith('.so'):
            _, abi, filename = name.split('/')
            libraries.setdefault(abi, set()).add(filename)
    if set(libraries) != expected:
        raise ValueError(f'Unexpected APK architectures: {sorted(libraries)}')
    needed = {'libapp.so', 'libflutter.so', 'libsherpa-onnx-jni.so',
              'libonnxruntime.so', 'libonnxruntime4j_jni.so'}
    if any(name.endswith(('.traineddata', '/libtesseract.so', '/libleptonica.so'))
           for name in bundle.namelist()):
        raise ValueError('Unexpected legacy OCR library or model in APK')
    if 'app/android/app/src/main/kotlin/dev/sierror/ledger/VoiceSemantics.kt' in items:
        needed.update({'libLiteRt.so', 'liblitertlm_jni.so'})
        if any(name.endswith('.litertlm') for name in bundle.namelist()):
            raise ValueError('The optional semantic model must not be bundled')
    for abi, files in libraries.items():
        if missing := needed - files:
            raise ValueError(f'Missing libraries for {abi}: {sorted(missing)}')
    if any(name.startswith('assets/xasr/') or name.endswith(('.zip', '.tar.bz2'))
           for name in bundle.namelist() if name.startswith('assets/')):
        raise ValueError('The optional speech pack must not be embedded in the APK')
    if any(info.compress_type != ZIP_DEFLATED for info in bundle.infolist()
           if info.filename.startswith('lib/') and info.filename.endswith('.so')):
        raise ValueError('Release native libraries must be compressed')
    check_ocr(bundle.read, 'assets/')
    for filename in NATIVE_NOTICES:
        data = bundle.read('assets/' + filename).replace(b'\r\n', b'\n')
        original = items[ANDROID_ASSETS + filename].replace(b'\r\n', b'\n')
        if data != original:
            raise ValueError(f'Packaged native notice differs from source: {filename}')


def snapshot(apk, output):
    revision, version, items = public_tree()
    if apk.name not in (f'Ledger-{version}-android-arm64.apk',
                        f'Ledger-{version}-android-arm64-signed.apk'):
        raise ValueError('Use the matching non-probe build')
    with ZipFile(apk) as bundle:
        check_native(bundle, items, {'arm64-v8a'})
        # Flutter includes the working tree's exact notice bytes in assets.
        # Git checkouts can differ only in CRLF text conversion on Windows.
        notice = 'app/assets/Lucide-LICENSE.txt'
        raw = bundle.read('assets/flutter_assets/assets/Lucide-LICENSE.txt')
        if raw.replace(b'\r\n', b'\n') != items[notice].replace(b'\r\n', b'\n'):
            raise ValueError('Lucide notice does not match the source')
        items[notice] = raw
        agpl = bundle.read('assets/flutter_assets/assets/AGPL-3.0.txt')
        if agpl.replace(b'\r\n', b'\n') != items['LICENSE']:
            raise ValueError('Bundled AGPL does not match the source')
        agent = 'app/android/app/src/main/assets/ledger-agent.md'
        bundled = bundle.read('assets/ledger-agent.md')
        if bundled.replace(b'\r\n', b'\n') != items[agent].replace(b'\r\n', b'\n'):
            raise ValueError('Computer guide does not match the source')
        items[agent] = bundled
        items['FLUTTER-NOTICES.txt'] = gzip.decompress(bundle.read('assets/flutter_assets/NOTICES.Z'))
    items['BUILD.txt'] = (f'Commit {revision}\nAPK SHA256 {hashlib.sha256(apk.read_bytes()).hexdigest()}\n'
                          'Ledger source: AGPL-3.0-only. See LICENSE, README.md and NOTICE.md.\n').encode()
    if output.suffix != '.zip':
        raise ValueError('Use a .zip destination')
    with ZipFile(output, 'x') as out:
        for name, content in sorted(items.items()):
            out.writestr(ZipInfo(name), content, compress_type=ZIP_DEFLATED)
    with ZipFile(output) as out:
        if out.testzip() is not None:
            raise ValueError('Archive validation failed')
    print(f'{len(items)} files, {output.name}, SHA256 {hashlib.sha256(output.read_bytes()).hexdigest()}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--tree', action='store_true', help='export a new clean directory without APK')
    parser.add_argument('apk', type=Path, nargs='?')
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    if args.tree and not args.apk:
        export_tree(args.output)
    elif not args.tree and args.apk:
        snapshot(args.apk, args.output)
    else:
        parser.error('supply either --tree DESTINATION or APK OUTPUT.zip')
