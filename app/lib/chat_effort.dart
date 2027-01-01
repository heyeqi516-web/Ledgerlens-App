part of 'services.dart';

const effortNames = {
  'minimal': '极低',
  'low': '低',
  'medium': '中',
  'high': '高',
  'xhigh': '极高',
  'max': '最高',
  'none': '关闭',
};

extension ChatEffort on OnlineServices {
  // Model metadata is scoped to its issuer. Do not persist any raw response.
  void _readLevels(String endpoint, Iterable<Json> items, Set<String> ids) {
    _levels.removeWhere((k, _) => k.$1 == endpoint);
    for (final item in items) {
      final id = item['id'], effort = item['effort'];
      if (id is! String || !ids.contains(id) || effort is! Json) continue;
      final values = effort['supported_levels'];
      if (values is! List) continue;
      final levels = values
          .whereType<String>()
          .where(effortNames.containsKey)
          .toSet()
          .toList();
      if (levels.isEmpty) continue;
      if (_levels.length >= 512) _levels.remove(_levels.keys.first);
      _levels[(endpoint, id)] = levels;
    }
  }

  List<String> get efforts => _supported(model);
  List<String> _supported(String model, {bool speech = false}) {
    final target = speech ? speechDestination : assistant;
    if (!validModelId(model)) return const [];
    final String endpoint;
    try {
      endpoint = fixedRoot(target.root);
    } on ServiceFailure {
      return const [];
    }
    final deep =
        target.providerId == 'deepseek' &&
        const {'deepseek-flash', 'deepseek-v4-pro'}.contains(model);
    final known = _levels[(endpoint, model)];
    if (known != null) {
      return [...known, if (deep && !known.contains('none')) 'none'];
    }
    if (deep) return const ['low', 'high', 'max', 'none'];
    if (target.providerId == 'gemini' &&
        endpoint == providers['gemini']!.root &&
        (model.startsWith('gemini-3') ||
            model.startsWith('gemini-4') ||
            model == 'gemini-flash-latest')) {
      return const ['low', 'medium', 'high'];
    }
    return const [];
  }

  String get effortPreference => 'reasoning.${conversationScope(this)}';
  String? get effort {
    final levels = efforts;
    if (levels.isEmpty) return null;
    final chosen = prefs[effortPreference];
    if (chosen is String && levels.contains(chosen)) return chosen;
    return levels.contains('low')
        ? 'low'
        : levels.where((e) => e != 'none').firstOrNull;
  }

  Json thinkingForSpeech(String id) {
    final levels = _supported(id, speech: true);
    return _thinking(
      levels.contains('low')
          ? 'low'
          : levels.where((v) => v != 'none').firstOrNull,
      speech: true,
    );
  }

  Json get thinkingParams => _thinking(effort);
  Json _thinking(String? level, {bool speech = false}) {
    if (level == null) return {};
    final deep =
        (speech ? speechDestination.providerId : providerId) == 'deepseek';
    return {
      if (deep) 'thinking': {'type': level == 'none' ? 'disabled' : 'enabled'},
      if (!deep || level != 'none') 'reasoning_effort': level,
    };
  }
}
