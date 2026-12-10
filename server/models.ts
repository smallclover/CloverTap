export type ReportedModel = {
  modelId?: string; modelFamily?: string; actualModelId?: string; actualModelFamily?: string;
  modelSource?: 'selected' | 'reported';
};

// Match model names, never a tool or provider name. Providers can namespace model IDs.
const families: [string, RegExp][] = [
  ['gpt', /^(?:gpt|o[134])(?:[-_.:]|$)|^codex-(?:mini|1)(?:[-_.:]|$)/],
  ['claude', /^claude(?:[-_.:]|$)/],
  ['grok', /^grok(?:[-_.:]|$)/],
  ['gemini', /^gemini(?:[-_.:]|$)/],
  ['deepseek', /^deepseek(?:[-_.:]|$)/],
  ['glm', /^(?:chatglm|glm)(?:\d|[-_.:]|$)/],
  ['kimi', /^kimi(?:[-_.:]|$)|^moonshot-v\d/],
  ['qwen', /^qwen(?:\d|[-_.:]|$)|^qwq(?:[-_.:]|$)/],
  ['minimax', /^minimax(?:[-_.:]|$)/],
  ['mistral', /^(?:mistral|mixtral|codestral|devstral|magistral|ministral)(?:[-_.:]|$)/],
  ['llama', /^llama(?:\d|[-_.:]|$)/],
  ['hunyuan', /^hunyuan(?:[-_.:]|$)|^hy[34](?:[-_.:]|$)/],
  ['mimo', /^mimo(?:[-_.:]|$)/],
  ['seed', /^seed(?:\d|[-_.:]|$)/],
  ['doubao', /^doubao(?:[-_.:]|$)/],
];

export function reportedModel(value: unknown): ReportedModel {
  if (typeof value !== 'string' || !value.trim()) return {};
  const name = value.trim().toLowerCase().split('/').at(-1) ?? '';
  const modelFamily = families.find(([, pattern]) => pattern.test(name))?.[0];
  return modelFamily ? { modelId: value, modelFamily } : { modelId: value };
}

export function sessionModel(selected: unknown, actual?: unknown): ReportedModel {
  const choice = reportedModel(selected), reported = resolvedModel(actual);
  if (!choice.modelId) return reported;
  return { ...choice, modelSource: 'selected', ...(reported.actualModelId ? {
    actualModelId: reported.actualModelId, actualModelFamily: reported.actualModelFamily,
  } : {}) };
}

export function resolvedModel(value: unknown): ReportedModel {
  if (typeof value !== 'string') return {};
  const identifier = value.trim();
  if (!/^[\p{L}\p{N}][\p{L}\p{N}_.+:/ -]{0,255}$/u.test(identifier) ||
      /^(?:auto|automatic|default|inherit|unknown|synthetic)$/i.test(identifier.split('/').at(-1) ?? '')) return {};
  const { modelId, modelFamily } = reportedModel(identifier);
  return { modelId, modelFamily, modelSource: 'reported', actualModelId: modelId, actualModelFamily: modelFamily };
}

export function assignModel(target: ReportedModel, model: ReportedModel) {
  const { modelId, modelFamily, modelSource, actualModelId, actualModelFamily } = model;
  Object.assign(target, { modelId, modelFamily, modelSource, actualModelId, actualModelFamily });
}
