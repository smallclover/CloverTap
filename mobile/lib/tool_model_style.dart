part of 'main.dart';

ModelChoice _modelFromCard(ToolCardModel? report) => ModelChoice(
      id: report?.modelId,
      family: report?.modelFamily,
      actualId: report?.actualModelId,
      actualFamily: report?.actualModelFamily,
      source: report?.isSelection == true
          ? 'selected'
          : report?.isReported == true
              ? 'reported'
              : null,
      origin: ModelOrigin.session,
    );

String? _cardModelSource(
  BuildContext context,
  ToolCardModel? report, {
  required bool cached,
  bool forWallet = false,
}) {
  if (report == null) return null;
  final selected = report.isSelection || report.isAuto;
  final source = switch (report.source) {
    ToolCardModelSource.active when selected =>
      MobileCopy.selectedInActiveSession,
    ToolCardModelSource.active when report.isReported =>
      MobileCopy.usedInActiveSession,
    ToolCardModelSource.active => MobileCopy.activeSessionModelEvidence,
    ToolCardModelSource.recent when selected => forWallet
        ? MobileCopy.walletRecentSelectedModel
        : MobileCopy.selectedInRecentSession,
    ToolCardModelSource.recent when report.isReported =>
      forWallet ? MobileCopy.walletRecentUsedModel : MobileCopy.lastUsedModel,
    ToolCardModelSource.recent => MobileCopy.recentSessionModelEvidence,
    ToolCardModelSource.configured => MobileCopy.toolConfigurationModel,
  };
  final label = source.of(context);
  return cached ? MobileCopy.cachedModelEvidence.of(context, [label]) : label;
}

bool _isQoderQwenFlash(ModelChoice model, String? toolId) =>
    toolId != null &&
    cloverToolBrand(toolId) == 'qoder' &&
    model.id?.toLowerCase() == 'qfmodel' &&
    (cloverReportedModelFamily(modelFamily: model.family) ?? 'qwen') == 'qwen';

String? _toolModelVisualFamily(ModelChoice model, {String? toolId}) {
  final artwork = model.visual;
  if (_isQoderQwenFlash(artwork, toolId)) return 'qwen';
  return cloverReportedModelFamily(
      modelId: artwork.id, modelFamily: artwork.family);
}

final _gptVariant = RegExp(r'^gpt[-_](\d+(?:\.\d+)*)[-_](sol|astra)$');
final _deepSeekFlash = RegExp(r'^deepseek(?:[-_](v\d+(?:\.\d+)*))?[-_]flash$');
final _qwenVision = RegExp(r'^qwen(\d+(?:\.\d+)*)?[-_]vl(?:[-_](.+))?$');
final _claudeVariant =
    RegExp(r'^claude-(sonnet|opus|haiku)-(\d+)(?:[-.](\d+))?$');

String _toolModelIdentifier(ModelChoice model) =>
    model.id?.split('/').last.toLowerCase().split(':').first ?? '';

String _toolSessionModelName(ModelChoice model, {String? toolId}) {
  if (_isQoderQwenFlash(model, toolId)) return 'Qwen Flash';
  final id = _toolModelIdentifier(model);
  final family = _toolModelVisualFamily(model);
  if (_gptVariant.firstMatch(id) case final match? when family == 'gpt') {
    final suffix = match[2] == 'astra' ? 'Astra' : 'Sol';
    return 'GPT-${match[1]} $suffix';
  }
  if (_deepSeekFlash.firstMatch(id) case final match?
      when family == 'deepseek') {
    final version = match[1]?.toUpperCase();
    return version == null ? 'DeepSeek Flash' : 'DeepSeek $version Flash';
  }
  if (_claudeVariant.firstMatch(id) case final match? when family == 'claude') {
    final variant = match[1]!;
    final minor = match[3] == null ? '' : '.${match[3]}';
    return 'Claude ${variant[0].toUpperCase()}${variant.substring(1)} ${match[2]}$minor';
  }
  return model.label;
}

String? _unknownAutoReply(BuildContext context, ModelChoice model,
        {MobileCopy label = MobileCopy.actualModelNotReported}) =>
    model.isAuto && model.actualReply == null ? label.of(context) : null;

String _modelEvidenceName(
  BuildContext context,
  ModelChoice model, {
  String? selection,
  String? toolId,
}) {
  final name = selection ?? _toolSessionModelName(model, toolId: toolId);
  final unknown = _unknownAutoReply(context, model);
  if (unknown != null) return '$name · $unknown';
  final reply = model.isSelection ? model.actualReply : null;
  if (reply == null || reply.id == model.id) return name;
  return MobileCopy.modelWithActualReply.of(
    context,
    [name, _toolSessionModelName(reply, toolId: toolId)],
  );
}

enum _ToolModelEffect {
  neutral,
  sol,
  astra,
  flash,
  vision;

  static _ToolModelEffect of(ModelChoice model) {
    final id = _toolModelIdentifier(model.visual);
    return switch (_toolModelVisualFamily(model)) {
      'gpt' => switch (_gptVariant.firstMatch(id)?[2]) {
          'sol' => sol,
          'astra' => astra,
          _ => neutral,
        },
      'deepseek' when _deepSeekFlash.hasMatch(id) => flash,
      'qwen' when _qwenVision.hasMatch(id) => vision,
      _ => neutral,
    };
  }
}
