import 'dart:ui' show Locale;

/// Gallery identifiers and display names shared by the CloverTap apps.
const cloverModelFamilyNames = <String, String>{
  'gpt': 'GPT',
  'claude': 'Claude',
  'grok': 'Grok',
  'gemini': 'Gemini',
  'deepseek': 'DeepSeek',
  'glm': 'GLM',
  'kimi': 'Kimi',
  'qwen': 'Qwen',
  'minimax': 'MiniMax',
  'mistral': 'Mistral',
  'llama': 'Llama',
  'hunyuan': '混元',
  'mimo': 'MiMo',
  'seed': 'Seed',
  'doubao': '豆包',
};

/// Display label for a known family. Persist and compare the original family ID.
String? cloverModelFamilyName(String? family, Locale locale) {
  if (locale.languageCode != 'zh') {
    if (family == 'hunyuan') return 'Hunyuan';
    if (family == 'doubao') return 'Doubao';
  }
  return cloverModelFamilyNames[family];
}

final _toolIdSeparators = RegExp(r'[\s_-]+');
String _toolIdKey(String id) =>
    id.trim().toLowerCase().replaceAll(_toolIdSeparators, '');

/// Tool identity is independent of the model used in an individual session.
String? cloverToolModelFamily(String toolId) => switch (_toolIdKey(toolId)) {
  'codex' || 'codexcli' || 'openaicodex' => 'gpt',
  'claude' || 'claudecode' => 'claude',
  'geminicli' => 'gemini',
  'kimicode' => 'kimi',
  'qwencode' => 'qwen',
  'deepseekharness' => 'deepseek',
  _ => cloverModelFamilyNames.containsKey(toolId) ? toolId : null,
};

bool isOpenCodeTool(String toolId) => _toolIdKey(toolId) == 'opencode';
const cloverOpenCodePortrait = 'opencode-tool-portrait.png';

String? cloverToolBrand(String toolId) => switch (_toolIdKey(toolId)) {
  'codex' || 'codexlocal' || 'codexcli' || 'openaicodex' => 'codex',
  'opencode' || 'opencodelocal' => 'opencode',
  'deepseekharness' || 'deepseekharnesslocal' => 'deepseek-harness',
  'claudecode' || 'claudecodelocal' => 'claude-code',
  _ => null,
};

final _modelNameSeparator = RegExp(r'[-_.:]');
final _modelFamilyPrefix = RegExp(r'^[a-z]+(?=$|[-_.:]|\d)');
final _numberedFamily = RegExp(r'^(?:chatglm|glm|llama|qwen|seed)\d');
final _gptAlias = RegExp(r'^(?:o[134]|codex-(?:mini|1))(?:[-_.:]|$)');
final _kimiAlias = RegExp(r'^moonshot-v\d');

/// Resolves artwork by the reported family, then by the actual model name.
String? cloverReportedModelFamily({String? modelId, String? modelFamily}) {
  final reported = modelFamily?.toLowerCase();
  if (cloverModelFamilyNames.containsKey(reported)) return reported;
  // A provider namespace can serve several different model families.
  final id = modelId?.toLowerCase().split('/').last;
  if (id == null) return null;
  if (_gptAlias.hasMatch(id)) return 'gpt';
  if (_kimiAlias.hasMatch(id)) return 'kimi';
  final prefix = _modelFamilyPrefix.stringMatch(id);
  if (prefix == null) return null;
  if (id.length > prefix.length &&
      !_modelNameSeparator.hasMatch(id[prefix.length]) &&
      !_numberedFamily.hasMatch(id)) {
    return null;
  }
  return switch (prefix) {
    'chatglm' => 'glm',
    'qwq' => 'qwen',
    'mixtral' ||
    'codestral' ||
    'devstral' ||
    'magistral' ||
    'ministral' => 'mistral',
    _ => cloverModelFamilyNames.containsKey(prefix) ? prefix : null,
  };
}
