import 'dart:ui' show Locale;

enum ToolCardModelSource { active, recent, configured }

/// A confirmed model selection and, for Auto, the model used by the tool.
class ToolCardModel {
  const ToolCardModel({
    this.modelId,
    this.modelFamily,
    this.actualModelId,
    this.actualModelFamily,
    this.isSelection = false,
    this.isReported = false,
    required this.source,
  });

  final String? modelId, modelFamily, actualModelId, actualModelFamily;
  final bool isSelection, isReported;
  final ToolCardModelSource source;

  static ToolCardModel? parse(Object? value) {
    if (value is! Map) return null;
    final source = switch (value['source']) {
      'active' => ToolCardModelSource.active,
      'recent' => ToolCardModelSource.recent,
      'configured' => ToolCardModelSource.configured,
      _ => null,
    };
    if (source == null) return null;
    final model = ToolCardModel(
      modelId: _field(value['modelId']),
      modelFamily: _field(value['modelFamily']),
      actualModelId: _field(value['actualModelId']),
      actualModelFamily: _field(value['actualModelFamily']),
      isSelection: value['modelSource'] == 'selected',
      isReported: value['modelSource'] == 'reported',
      source: source,
    );
    return model.modelId != null || model.modelFamily != null ? model : null;
  }

  static String? _field(Object? value) =>
      value is String && value.trim().isNotEmpty ? value.trim() : null;

  bool get isAuto =>
      (modelId ?? modelFamily)?.split('/').last.toLowerCase() == 'auto';

  bool get _hasActualModel => actualModelId != null &&
      actualModelId!.split('/').last.toLowerCase() != 'auto';

  String? get artworkId => isAuto ? (_hasActualModel ? actualModelId : null) : modelId;
  String? get artworkFamily => isAuto ? (_hasActualModel ? actualModelFamily : null) : modelFamily;

  String? _label(String? id, String? family, Locale locale) =>
      id ?? cloverModelFamilyName(family, locale) ?? family;

  String? label(Locale locale) =>
      isAuto ? 'Auto' : _label(modelId, modelFamily, locale);

  String? actualLabel(Locale locale) =>
      (isAuto || isSelection) && _hasActualModel && actualModelId != modelId
          ? _label(actualModelId, actualModelFamily, locale)
          : null;
}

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

/// A cached descriptor may retain an older source ID and the product's display name.
/// This lookup is presentation-only. Requests and grants keep the original ID.
String? cloverToolBrand(String toolId, {String? displayName}) =>
    _brandForId(toolId) ?? (displayName == null ? null : _brandForId(displayName));

const cloverBundledToolMarks = {'codex', 'opencode', 'deepseek-harness', 'claude-code'};

String? _brandForId(String id) => switch (_toolIdKey(id)) {
  'codex' || 'codexlocal' || 'codexcli' || 'openaicodex' => 'codex',
  'opencode' || 'opencodelocal' => 'opencode',
  'deepseekharness' || 'deepseekharnesslocal' => 'deepseek-harness',
  'claudecode' || 'claudecodelocal' => 'claude-code',
  'qoder' || 'qoderlocal' || 'qoderdesktop' || 'qoderapp' || 'qoderide' => 'qoder',
  'workbuddy' || 'workbuddylocal' => 'workbuddy',
  'antigravity' ||
  'antigravitylocal' ||
  'antigravityapp' ||
  'antigravityide' ||
  'googleantigravity' ||
  'googleantigravityapp' ||
  'googleantigravityide' => 'antigravity',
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
