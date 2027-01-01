/// Only hashes of random device keys are recognized. No reusable access grant
/// is saved and neither a host name nor an IP address identifies a computer.
class ComputerSettings {
  ComputerSettings(this.options);
  final Map<String, dynamic> options;
  static const durations = [5, 15, 30, 60];
  static const _minutes = 'link.minutes', _devices = 'link.devices';
  static final _id = RegExp(r'^[a-f0-9]{64}$');
  static String validFingerprint(Object? value) =>
      value is String && _id.hasMatch(value) ? value : '';
  bool get configured =>
      options.containsKey(_minutes) || options.containsKey(_devices);
  int get minutes =>
      durations.contains(options[_minutes]) ? options[_minutes] as int : 15;
  set minutes(int n) {
    if (!durations.contains(n)) throw ArgumentError.value(n);
    options[_minutes] = n;
  }

  Map<String, String> get devices {
    final rows = options[_devices];
    if (rows is! Map) return {};
    return {
      for (final e in rows.entries)
        if (validFingerprint(e.key).isNotEmpty && e.value is String)
          e.key as String: e.value as String,
    };
  }

  void setDevice(String hash, String? name) {
    if (validFingerprint(hash).isEmpty) return;
    final known = devices;
    known.remove(hash);
    if (name != null && name.trim().isNotEmpty) known[hash] = name.trim();
    if (known.length > 12) known.remove(known.keys.first);
    options[_devices] = known;
  }
}

/// The phone serves the protocol details on demand. The clipboard contains
/// only the task and the pinned bootstrap command for this session.
String agentPrompt(String raw) {
  final bits = raw.split('|');
  final address = bits.first;
  if (bits.length != 3) return '用 ledger_connect 连接 $address，向我展示核对码，等我在手机授权。';
  final ip = address.split('/').first;
  return '''请在本机连接我的 Ledger，按手机返回的配对说明操作，给我六位码。Windows 用 curl.exe。
curl --http1.1 --noproxy "*" -ksS --pinnedpubkey "sha256//${bits[1]}" -H "Authorization: Bearer ${bits[2]}" --json "{}" https://$ip:43762/ledger''';
}
