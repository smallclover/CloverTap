export type ReportedModel = { modelId?: string; modelFamily?: string };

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
  ['hunyuan', /^hunyuan(?:[-_.:]|$)/],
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
