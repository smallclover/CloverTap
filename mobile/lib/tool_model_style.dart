part of 'main.dart';

String? _toolModelVisualFamily(ModelChoice model) =>
    cloverReportedModelFamily(modelId: model.id, modelFamily: model.family);

final _gptVariant = RegExp(r'^gpt[-_](\d+(?:\.\d+)*)[-_](sol|astra)$');
final _deepSeekFlash = RegExp(r'^deepseek(?:[-_](v\d+(?:\.\d+)*))?[-_]flash$');
final _qwenVision = RegExp(r'^qwen(\d+(?:\.\d+)*)?[-_]vl(?:[-_](.+))?$');
final _claudeVariant =
    RegExp(r'^claude-(sonnet|opus|haiku)-(\d+)(?:[-.](\d+))?$');

String _toolModelIdentifier(ModelChoice model) =>
    model.id?.split('/').last.toLowerCase().split(':').first ?? '';

String _toolSessionModelName(ModelChoice model) {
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

enum _ToolModelEffect {
  neutral,
  sol,
  astra,
  flash,
  vision;

  static _ToolModelEffect of(ModelChoice model) {
    final id = _toolModelIdentifier(model);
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
