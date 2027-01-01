part of 'services.dart';

// Native function calls and JSON-only endpoints feed the same closed parser.
// A tool call may request a preview. Only the app owns retrieval and edits.
abstract final class LedgerFunctions {
  static Json _fn(
    String name,
    String description,
    Json properties,
    List<String> required,
  ) => {
    'type': 'function',
    'function': {
      'name': name,
      'description': description,
      'parameters': {
        'type': 'object',
        'properties': properties,
        'required': required,
        'additionalProperties': false,
      },
    },
  };

  static const _text = {'type': 'string'};
  static const _period = {
    'description': '相对日期名或日期范围，采用系统说明中的格式',
    'oneOf': [
      _text,
      {
        'type': 'object',
        'properties': {'start': _text, 'end': _text},
        'required': ['start', 'end'],
        'additionalProperties': false,
      },
    ],
  };

  static List<Json> catalog() => [
    _fn(
      'lookup_guide',
      '按功能词查阅 Ledger 内置说明。界面、设置和操作问题必须先查，不要凭经验编造。',
      {'query': _text},
      ['query'],
    ),
    _fn(
      'read_ledger',
      '请求查账，应用核对范围与权限。无需用文字索要授权。',
      {
        'period': _period,
        'fields': {
          'type': 'array',
          'items': {
            'type': 'string',
            'enum': [for (final f in ChatField.values) f.name],
          },
        },
      },
      ['fields'],
    ),
    _fn(
      'plot_ledger',
      '由应用计算并绘图。',
      {
        'kind': {
          'type': 'string',
          'enum': ['pie', 'line', 'bar', 'histogram'],
        },
        'period': _period,
        'flow': _text,
      },
      ['kind', 'period'],
    ),
  ];

  static List<Json> changes(String op) => [
    _fn(
      'prepare_change',
      '按用户明确指令起草一笔收支，等待用户确认。',
      {
        'op': {
          'type': 'string',
          'enum': [op],
        },
        'period': _period,
        'flow': _text,
        'unit': _text,
        if (op != 'add') 'match': _text,
        if (op != 'delete') ...{
          'title': _text,
          'category': _text,
          'amount': _text,
          'excludeBudget': {'type': 'boolean'},
        },
      },
      ['op', 'period'],
    ),
  ];

  static String decode(Object? calls, List<Json> allowed) {
    const bad = ServiceFailure('请一次只处理一个请求');
    if (calls is! List || calls.length != 1 || calls.single is! Json) throw bad;
    final fn = calls.single['function'];
    if (fn is! Json ||
        fn['arguments'] is! String ||
        !allowed.any((entry) => entry['function']['name'] == fn['name'])) {
      throw bad;
    }
    final raw = fn['arguments'] as String;
    if (raw.length > 4096) throw bad;
    final Object? args;
    try {
      args = jsonDecode(raw);
    } on FormatException {
      throw bad;
    }
    if (args is! Json) throw bad;
    final parameters =
        allowed.firstWhere(
              (entry) => entry['function']['name'] == fn['name'],
            )['function']['parameters']
            as Json;
    final properties = parameters['properties'] as Json;
    if (args.keys.any((key) => !properties.containsKey(key)) ||
        !(parameters['required'] as List).every(args.containsKey)) {
      throw bad;
    }
    final tool = switch (fn['name']) {
      'lookup_guide' => 'help',
      'plot_ledger' => 'chart',
      'prepare_change' => 'prepare',
      'read_ledger' => null,
      _ => throw bad,
    };
    return jsonEncode({'tool': ?tool, ...args});
  }
}
