part of 'book.dart';

// Suggestions seed each category independently. An empty saved list is a
// deliberate choice, even when the same merchant occurs in later entries.
class MerchantShelf {
  static const limit = 1000;
  Iterable<String> get names => _pinned.values.expand((items) => items);
  bool get isNotEmpty => _pinned.isNotEmpty;
  final _pinned = <String, List<String>>{};
  bool customized(String id) => _pinned.containsKey(id);
  void reset(String id) => _pinned.remove(id);
  void set(String id, List<String> names) {
    _pinned[id] = List.unmodifiable(names);
  }

  String? categoryFor(String title) {
    final name = title.trim();
    if (name.isEmpty) return null;
    String? chosen;
    for (final entry in _pinned.entries) {
      if (!entry.value.contains(name)) continue;
      if (chosen != null) return null;
      chosen = entry.key;
    }
    if (chosen != null) return chosen;
    final seed = starterShopCategories[name];
    return _pinned.containsKey(seed) ? null : seed;
  }

  Map<String, List<String>> resolve(
    LedgerBook b, {
    Set<String> excluded = const {},
    bool defaults = false,
  }) {
    final seeds = <String, List<String>>{};
    for (final g in starterShopGroups) {
      (seeds[g.$2] ??= []).addAll(g.$3);
    }
    for (final item in b.merchants.entries.take(80)) {
      final c = b.category(item.value);
      if (c == null || c.hidden || c.income) continue;
      (seeds[c.parent.isEmpty ? c.id : c.parent] ??= []).add(item.key);
    }
    final result = <String, List<String>>{};
    for (final c in b.categories) {
      if (c.hidden || c.income || c.parent.isNotEmpty) continue;
      final names = (!defaults ? _pinned[c.id] : null) ?? seeds[c.id];
      if (names == null) continue;
      final seen = <String>{};
      for (final name in names.map((s) => s.trim())) {
        if (name.isNotEmpty &&
            !excluded.contains(name) &&
            seen.add(name.toLowerCase())) {
          (result[c.id] ??= []).add(name);
        }
      }
    }
    return result;
  }

  Json encode(LedgerBook b) => {
    for (final c in b.categories)
      if (customized(c.id) && c.parent.isEmpty && !c.income)
        c.id: _pinned[c.id],
  };
  void restore(LedgerBook b, dynamic data) {
    if (data is! Json || data.length > 1500) {
      throw const FormatException('常用商家无效');
    }
    for (final entry in data.entries) {
      final category = b.category(entry.key);
      final list = entry.value;
      if (category == null ||
          category.income ||
          category.parent.isNotEmpty ||
          list is! List ||
          list.length > limit ||
          list.any((s) => s is! String || s.trim().isEmpty || s.length > 140)) {
        throw const FormatException('常用商家无效');
      }
      set(entry.key, list.cast<String>());
    }
  }
}

const starterShopGroups = <(String, String, List<String>)>[
  (
    '吃饭外卖',
    'food',
    [
      '塔斯汀',
      '麦当劳',
      '肯德基',
      '美团',
      '饿了么',
      '京东外卖',
      '海底捞',
      '必胜客',
      '汉堡王',
      '沙县小吃',
      '便利蜂',
    ],
  ),
  (
    '咖啡奶茶',
    'coffee',
    ['瑞幸咖啡', '星巴克', '喜茶', '霸王茶姬', '蜜雪冰城', '库迪咖啡', '古茗', '茶百道', '沪上阿姨'],
  ),
  ('打车出行', 'train', ['滴滴出行', '高德地图', '哈啰出行', 'Uber']),
  (
    '交通出行',
    'train',
    ['地铁', '公交', '铁路12306', '高德打车', '共享单车', '加油站', '停车场', '出租车', '顺风车'],
  ),
  (
    '购物',
    'market',
    ['淘宝', '京东', '拼多多', '闲鱼', '得物', '天猫', '抖音商城', '唯品会', '小红书', '宜家'],
  ),
  (
    '日用生鲜',
    'daily',
    ['盒马', '山姆', '沃尔玛', '永辉超市', '叮咚买菜', '美团买菜', '朴朴超市', '全家', '罗森', '小象超市'],
  ),
  ('快递物流', 'daily', ['顺丰速运', '菜鸟', '京东快递', '中通快递', '邮政快递']),
  (
    '娱乐',
    'music',
    ['猫眼', '淘票票', '哔哩哔哩', '网易云音乐', 'QQ音乐', '爱奇艺', '优酷', '腾讯视频', '芒果TV', '电影院'],
  ),
  (
    '订阅服务',
    'cloud',
    [
      'iCloud',
      'Apple Music',
      'Spotify',
      'Netflix',
      'YouTube',
      'ChatGPT',
      'GitHub',
      'Notion',
      '1Password',
      '百度网盘',
    ],
  ),
  ('通讯', 'phone', ['中国移动', '中国电信', '中国联通', '宽带', '手机话费']),
  ('旅行住宿', 'trip', ['携程', '飞猪', '去哪儿', '酒店', '民宿']),
  ('生活缴费', 'home', ['房租', '水费', '电费', '燃气费', '物业费']),
  ('医疗健康', 'doctor', ['医院', '药店', '体检', '门诊', '牙科']),
];
final starterShopCategories = {
  for (final g in starterShopGroups)
    for (final s in g.$3) s: g.$2,
};

/// A shortcut's position is independent of the suggested posting category.
extension MerchantMemory on LedgerBook {
  static const off = '!off', ambiguous = '!mixed';
  Category? suggestMerchant(String title, {bool income = false}) {
    final name = title.trim();
    final rule = merchantRules[name];
    if (rule == off || rule == ambiguous) return null;
    final choice =
        rule ?? merchants[name] ?? (income ? null : shops.categoryFor(name));
    final c = category(choice ?? '');
    if (c == null ||
        c.hidden ||
        c.income != income ||
        c.parent.isNotEmpty && category(c.parent)?.hidden != false) {
      return null;
    }
    return c;
  }

  void rememberMerchant(String title, Category selected) {
    final name = title.trim();
    if (name.isEmpty ||
        name == selected.name ||
        merchantRules.containsKey(name)) {
      return;
    }
    final previous = merchants[name];
    if (previous != null &&
        previous != selected.id &&
        category(previous)?.income == selected.income) {
      merchantRules[name] = ambiguous;
      return;
    }
    merchants[name] = selected.id;
  }

  void setMerchantRule(String title, String? rule) {
    final name = title.trim();
    if (name.isEmpty || name.length > 140) {
      throw const FormatException('请检查商家名称');
    }
    if (rule != null && rule != off && category(rule)?.income != false) {
      throw const FormatException('请选择支出分类');
    }
    if (rule == null) {
      merchantRules.remove(name);
    } else {
      merchantRules[name] = rule;
    }
    merchants.remove(name);
    touch();
  }
}
