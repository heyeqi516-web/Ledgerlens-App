import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// The host owns the non-exportable key and supplies a fresh IV per operation.
/// Bounded frames keep multi-megabyte snapshots out of platform channel buffers.
typedef BackupCodec = Future<Uint8List> Function(
  bool seal,
  String scope,
  Uint8List bytes,
);

class BackupVault {
  const BackupVault(this.codec);
  final BackupCodec codec;
  static const _magic = 'LGRB1';
  static const _block = 256 * 1024;
  static const _overhead = 12 + 16;
  static const _header = 5 + 16 + 4;
  static const limit = 64 * 1024 * 1024;
  static bool protected(List<int> prefix) =>
      prefix.length >= 5 &&
      ascii.decode(prefix.sublist(0, 5), allowInvalid: true) == _magic;

  Future<void> write(File target, String name, String text) async {
    final data = utf8.encode(text);
    if (data.isEmpty || data.length > limit) {
      throw const FormatException('备份大小无效');
    }
    final head = Uint8List(_header)..setAll(0, ascii.encode(_magic));
    final random = math.Random.secure();
    for (int i = 5; i < 21; i++) {
      head[i] = random.nextInt(256);
    }
    ByteData.sublistView(head).setUint32(21, data.length);
    final output = await target.open(mode: FileMode.write);
    try {
      await output.writeFrom(head);
      for (int i = 0; i < data.length; i += _block) {
        final block = Uint8List.sublistView(
          data,
          i,
          math.min(i + _block, data.length),
        );
        final sealed = await codec(true, _scope(name, head, i), block);
        if (sealed.length != block.length + _overhead) {
          throw const FormatException('备份加密失败');
        }
        await output.writeFrom(sealed);
      }
      await output.flush();
    } finally {
      await output.close();
    }
    // Never publish a backup that cannot be reopened with this device's key.
    if (await read(target, name) != text) throw const FormatException('备份校验失败');
  }

  // Authenticate the file identity, logical name, length and order of frames.
  String _scope(String name, Uint8List head, int offset) =>
      '$name/${base64Encode(head)}/$offset';
  Future<String> read(File file, String name) async {
    final input = await file.open();
    try {
      final head = await input.read(_header);
      if (head.length != _header || !protected(head)) {
        throw const FormatException('备份格式无效');
      }
      final count = ByteData.sublistView(head).getUint32(21);
      if (count == 0 ||
          count > limit ||
          await input.length() !=
              _header + count + ((count + _block - 1) ~/ _block) * _overhead) {
        throw const FormatException('备份不完整');
      }
      final data = Uint8List(count);
      for (int i = 0; i < count; i += _block) {
        final size = math.min(count - i, _block);
        final bytes = await input.read(size + _overhead);
        final decoded = await codec(false, _scope(name, head, i), bytes);
        if (decoded.length != size) throw const FormatException('备份校验失败');
        data.setAll(i, decoded);
      }
      return utf8.decode(data);
    } finally {
      await input.close();
    }
  }
}
