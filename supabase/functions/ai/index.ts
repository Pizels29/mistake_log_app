// Mistake Log AI proxy — Supabase Edge Function (Deno).
//
// Handles two request shapes:
//   1. Action requests from the app:
//      { action: "analyze_mistake" | "explain_mistake" | "detect_weaknesses",
//        promptVersion: "v1", context: {...} }  (+ style for explanations)
//   2. Question generation requests:
//      { subject, classId, topic, difficulty, questionCount, questionType,
//        sourceQuestion?, sourceCorrectAnswer?, sourceStudentAnswer?,
//        sourceWhyWrong?, sourceExplanation? }
//
// The Gemini API key stays in Edge Function secrets (GEMINI_API_KEY).
// Responses are validated before they reach the app so a bad model answer
// cannot break the client.
//
// Deploy: supabase functions deploy ai
// Secrets: supabase secrets set GEMINI_API_KEY=... GEMINI_MODEL=gemini-2.5-flash
// Keep the default JWT verification on, and pass the public anon key from the
// app as AI_PROXY_TOKEN.

import {
  analyzePrompt,
  explainPrompt,
  generationPrompt,
  PROMPT_VERSION,
  weaknessPrompt,
  type GenerationInput,
  type PromptSpec,
} from "./prompts.ts";

const corsHeaders: Record<string, string> = {
  "access-control-allow-origin": "*",
  "access-control-allow-headers":
    "authorization, x-client-info, apikey, content-type",
  "access-control-allow-methods": "POST, OPTIONS",
};

const MAX_BODY_CHARS = 120_000;
const MAX_CONTEXT_CHARS = 40_000;
const EXPLANATION_STYLES = new Set([
  "simple",
  "stepByStep",
  "underlyingConcept",
  "alternativeSolution",
  "whyWrong",
]);

type Json = Record<string, unknown>;

class UpstreamError extends Error {
  status: number;
  constructor(status: number, message: string) {
    super(message);
    this.status = status;
  }
}

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...corsHeaders,
      "content-type": "application/json; charset=utf-8",
      "cache-control": "no-store",
    },
  });
}

function error(status: number, message: string): Response {
  return json(status, { error: message });
}

// ---------------------------------------------------------------------------
// Validation helpers
// ---------------------------------------------------------------------------

function isRecord(value: unknown): value is Json {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function hasText(value: unknown, maxLength: number): value is string {
  return (
    typeof value === "string" &&
    value.trim().length > 0 &&
    value.trim().length <= maxLength
  );
}

function optionalText(value: unknown, maxLength: number): string | undefined | null {
  if (value === undefined || value === null) return undefined;
  if (!hasText(value, maxLength)) return null;
  return value.trim();
}

function textList(
  value: unknown,
  minItems: number,
  maxItems: number,
  maxLength = 1200,
): string[] | null {
  if (!Array.isArray(value) || value.length < minItems || value.length > maxItems) {
    return null;
  }
  const result: string[] = [];
  for (const entry of value) {
    if (!hasText(entry, maxLength)) return null;
    result.push(entry.trim());
  }
  return result;
}

function parseConfidence(value: unknown): "low" | "medium" | "high" | null {
  if (typeof value !== "string") return null;
  const normalized = value.trim().toLowerCase();
  if (normalized === "low" || normalized === "medium" || normalized === "high") {
    return normalized;
  }
  return null;
}

function validateAnalysis(raw: unknown): Json | null {
  if (!isRecord(raw)) return null;
  if (!hasText(raw.concept, 240) || !hasText(raw.reasoningError, 2000)) {
    return null;
  }
  const confirmedFacts = textList(raw.confirmedFacts, 0, 10);
  const missingPrerequisites = textList(raw.missingPrerequisites, 0, 10);
  const suggestedApproach = textList(raw.suggestedApproach, 1, 10);
  const reviewTopics = textList(raw.reviewTopics, 0, 10);
  if (
    !confirmedFacts ||
    !missingPrerequisites ||
    !suggestedApproach ||
    !reviewTopics
  ) {
    return null;
  }
  if (!Array.isArray(raw.likelyCauses) || raw.likelyCauses.length > 6) {
    return null;
  }
  const likelyCauses: Json[] = [];
  for (const row of raw.likelyCauses) {
    if (!isRecord(row) || !hasText(row.text, 1200) || !hasText(row.evidence, 1200)) {
      return null;
    }
    const confidence = parseConfidence(row.confidence);
    if (!confidence) return null;
    likelyCauses.push({
      text: row.text.trim(),
      evidence: row.evidence.trim(),
      confidence,
    });
  }
  return {
    concept: raw.concept.trim(),
    confirmedFacts,
    reasoningError: raw.reasoningError.trim(),
    likelyCauses,
    missingPrerequisites,
    suggestedApproach,
    reviewTopics,
  };
}

function validateExplanation(raw: unknown): string | null {
  if (!isRecord(raw) || !hasText(raw.explanation, 16000)) return null;
  return raw.explanation.trim();
}

function validateWeaknessReport(raw: unknown): Json | null {
  if (!isRecord(raw) || !hasText(raw.summary, 2000)) return null;
  if (!Array.isArray(raw.patterns) || raw.patterns.length > 10) return null;
  const patterns: Json[] = [];
  for (const row of raw.patterns) {
    if (!isRecord(row) || !hasText(row.topic, 200)) return null;
    if (!hasText(row.evidence, 1200) || !hasText(row.recommendation, 1200)) {
      return null;
    }
    const count = row.mistakeCount;
    if (
      typeof count !== "number" ||
      !Number.isInteger(count) ||
      count < 0
    ) {
      return null;
    }
    const confidence = parseConfidence(row.confidence);
    if (!confidence) return null;
    let accuracy: number | null = null;
    if (row.accuracy !== null && row.accuracy !== undefined) {
      if (
        typeof row.accuracy !== "number" ||
        !Number.isFinite(row.accuracy) ||
        row.accuracy < 0 ||
        row.accuracy > 1
      ) {
        return null;
      }
      accuracy = Math.round(row.accuracy * 1000) / 1000;
    }
    patterns.push({
      topic: row.topic.trim(),
      mistakeCount: count,
      evidence: row.evidence.trim(),
      recommendation: row.recommendation.trim(),
      confidence,
      accuracy,
    });
  }
  return { summary: raw.summary.trim(), patterns };
}

function validateGeneration(raw: unknown, input: GenerationInput): Json[] | null {
  if (!isRecord(raw) || !Array.isArray(raw.questions)) return null;
  if (raw.questions.length !== input.questionCount) return null;
  const seenPrompts = new Set<string>();
  const questions: Json[] = [];
  for (const row of raw.questions) {
    if (!isRecord(row)) return null;
    if (row.type !== input.questionType) return null;
    if (!hasText(row.prompt, 4000) || !hasText(row.explanation, 4000)) {
      return null;
    }
    const prompt = row.prompt.trim();
    const promptKey = prompt.toLowerCase();
    if (seenPrompts.has(promptKey)) return null;
    seenPrompts.add(promptKey);
    const base: Json = {
      type: input.questionType,
      prompt,
      explanation: row.explanation.trim(),
      difficulty: input.difficulty,
    };
    if (input.questionType === "shortAnswer") {
      if (row.options !== undefined && row.options !== null) return null;
      if (
        !Array.isArray(row.correctAnswer) ||
        row.correctAnswer.length < 1 ||
        row.correctAnswer.length > 5
      ) {
        return null;
      }
      const answers: string[] = [];
      for (const entry of row.correctAnswer) {
        if (!hasText(entry, 500)) return null;
        answers.push(entry.trim());
      }
      questions.push({ ...base, correctAnswer: answers });
      continue;
    }
    const options = textList(row.options, 2, 8, 500);
    if (!options) return null;
    const uniqueOptions = new Set(options.map((option) => option.toLowerCase()));
    if (uniqueOptions.size !== options.length) return null;
    if (input.questionType === "mcq") {
      const answer = row.correctAnswer;
      if (
        typeof answer !== "number" ||
        !Number.isInteger(answer) ||
        answer < 0 ||
        answer >= options.length
      ) {
        return null;
      }
      questions.push({ ...base, options, correctAnswer: answer });
    } else {
      if (!Array.isArray(row.correctAnswer) || row.correctAnswer.length < 1) {
        return null;
      }
      const indexes: number[] = [];
      for (const entry of row.correctAnswer) {
        if (
          typeof entry !== "number" ||
          !Number.isInteger(entry) ||
          entry < 0 ||
          entry >= options.length ||
          indexes.includes(entry)
        ) {
          return null;
        }
        indexes.push(entry);
      }
      indexes.sort((a, b) => a - b);
      questions.push({ ...base, options, correctAnswer: indexes });
    }
  }
  return questions;
}

// ---------------------------------------------------------------------------
// Gemini call
// ---------------------------------------------------------------------------

function stripFences(text: string): string {
  const trimmed = text.trim();
  if (!trimmed.startsWith("```")) return trimmed;
  return trimmed
    .replace(/^```(?:json)?\s*/i, "")
    .replace(/\s*```$/, "")
    .trim();
}

function extractText(payload: unknown): string | null {
  if (!isRecord(payload)) return null;
  const candidates = payload.candidates;
  if (!Array.isArray(candidates) || candidates.length === 0) return null;
  const candidate = candidates[0];
  if (!isRecord(candidate)) return null;
  const content = candidate.content;
  if (!isRecord(content) || !Array.isArray(content.parts)) return null;
  const parts: string[] = [];
  for (const part of content.parts) {
    if (isRecord(part) && typeof part.text === "string") {
      parts.push(part.text);
    }
  }
  const text = parts.join("").trim();
  return text.length > 0 ? text : null;
}

function cleanEnvValue(value: string | undefined): string {
  if (!value) return "";
  let trimmed = value.trim();
  if (
    (trimmed.startsWith('"') && trimmed.endsWith('"')) ||
    (trimmed.startsWith("'") && trimmed.endsWith("'"))
  ) {
    trimmed = trimmed.slice(1, -1).trim();
  }
  return trimmed;
}

function redactSecrets(text: string): string {
  return text.replace(/AIza[0-9A-Za-z_-]{20,}/g, "[REDACTED_KEY]");
}

interface GeminiResult {
  data: unknown;
  model: string;
}

const DEFAULT_GEMINI_MODEL = "gemini-3.5-flash";

async function callGeminiSingle(
  spec: PromptSpec,
  apiKey: string,
  model: string,
  includeThinkingDisable = !model.includes("lite"),
): Promise<
  | { ok: true; data: unknown }
  | { ok: false; retryNextModel: boolean; status: number; message: string }
> {
  const url =
    `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`;
  const generationConfig: Record<string, unknown> = {
    temperature: spec.temperature,
    maxOutputTokens: Math.max(spec.maxOutputTokens, 4096),
    responseMimeType: "application/json",
    ...(includeThinkingDisable ? { thinkingConfig: { thinkingBudget: 0 } } : {}),
  };

  let response: Response;
  try {
    response = await fetch(url, {
      method: "POST",
      headers: {
        "content-type": "application/json",
        "x-goog-api-key": apiKey,
      },
      body: JSON.stringify({
        systemInstruction: { parts: [{ text: spec.system }] },
        contents: [{ role: "user", parts: [{ text: spec.user }] }],
        generationConfig,
      }),
      signal: AbortSignal.timeout(35_000),
    });
  } catch (err) {
    if (
      err instanceof DOMException &&
      (err.name === "TimeoutError" || err.name === "AbortError")
    ) {
      return {
        ok: false,
        retryNextModel: false,
        status: 504,
        message: "The AI provider timed out. Please try again.",
      };
    }
    return {
      ok: false,
      retryNextModel: false,
      status: 502,
      message: "Could not reach the AI provider. Please try again.",
    };
  }

  if (response.status === 429) {
    return {
      ok: false,
      retryNextModel: true,
      status: 429,
      message:
        "The AI service is busy (quota or rate limit reached). Wait a moment and try again.",
    };
  }

  if (!response.ok) {
    let upstreamReason = "";
    let upstreamCode = "";
    try {
      const errBody = await response.json();
      if (isRecord(errBody) && isRecord(errBody.error)) {
        if (typeof errBody.error.status === "string") {
          upstreamCode = errBody.error.status;
        }
        if (typeof errBody.error.message === "string") {
          upstreamReason = redactSecrets(errBody.error.message.trim());
        }
      }
    } catch {
      // Ignore unparseable error body
    }
    console.error("Gemini upstream error", {
      model,
      includeThinkingDisable,
      httpStatus: response.status,
      upstreamCode,
      upstreamReason,
    });

    if (includeThinkingDisable && response.status === 400) {
      return callGeminiSingle(spec, apiKey, model, false);
    }

    if (
      response.status === 404 ||
      upstreamCode === "NOT_FOUND" ||
      upstreamReason.toLowerCase().includes("not found") ||
      upstreamReason.toLowerCase().includes("no longer available") ||
      upstreamReason.toLowerCase().includes("deprecated")
    ) {
      return {
        ok: false,
        retryNextModel: true,
        status: 502,
        message: `Model "${model}" is unavailable (${upstreamReason || "not found"}).`,
      };
    }

    if (
      upstreamReason.toLowerCase().includes("api key not valid") ||
      upstreamReason.toLowerCase().includes("api_key_invalid")
    ) {
      return {
        ok: false,
        retryNextModel: false,
        status: 503,
        message:
          "The server GEMINI_API_KEY was rejected by Google Gemini. Update it with `supabase secrets set GEMINI_API_KEY=...`.",
      };
    }

    return {
      ok: false,
      retryNextModel: response.status === 400 || response.status >= 500,
      status: 502,
      message: upstreamReason
        ? `The AI provider returned an error (${response.status}): ${upstreamReason}`
        : `The AI provider returned HTTP ${response.status}.`,
    };
  }

  let payload: unknown;
  try {
    payload = await response.json();
  } catch {
    return {
      ok: false,
      retryNextModel: false,
      status: 502,
      message: "The AI provider returned an unreadable response.",
    };
  }
  const text = extractText(payload);
  if (!text) {
    return {
      ok: false,
      retryNextModel: false,
      status: 502,
      message:
        "The AI provider returned no answer. It may have blocked the request.",
    };
  }
  try {
    return { ok: true, data: JSON.parse(stripFences(text)) };
  } catch {
    return {
      ok: false,
      retryNextModel: false,
      status: 502,
      message: "The AI returned invalid JSON. Please retry.",
    };
  }
}

async function callGemini(
  spec: PromptSpec,
  apiKey: string,
  configuredModel: string,
): Promise<GeminiResult> {
  const candidates = Array.from(
    new Set([
      configuredModel,
      DEFAULT_GEMINI_MODEL,
      "gemini-3.5-flash-lite",
      "gemini-flash-lite-latest",
      "gemini-flash-latest",
    ]),
  );

  let lastStatus = 502;
  let lastMessage = "The AI provider returned an error.";
  for (const candidate of candidates) {
    const result = await callGeminiSingle(spec, apiKey, candidate);
    if (result.ok) {
      return { data: result.data, model: candidate };
    }
    lastStatus = result.status;
    lastMessage = result.message;
    if (!result.retryNextModel) {
      break;
    }
  }
  throw new UpstreamError(lastStatus, lastMessage);
}

// ---------------------------------------------------------------------------
// Handlers
// ---------------------------------------------------------------------------

async function handleAction(
  action: string,
  body: Json,
  apiKey: string,
  configuredModel: string,
): Promise<Response> {
  const context = body.context;
  if (!isRecord(context)) {
    return error(400, "A context object is required.");
  }
  if (JSON.stringify(context).length > MAX_CONTEXT_CHARS) {
    return error(413, "The context is too large.");
  }

  if (action === "analyze_mistake") {
    const { data, model } = await callGemini(
      analyzePrompt(context),
      apiKey,
      configuredModel,
    );
    const analysis = validateAnalysis(data);
    if (!analysis) {
      return error(502, "The AI returned an invalid analysis. Please retry.");
    }
    return json(200, { analysis: { ...analysis, model } });
  }

  if (action === "explain_mistake") {
    const style = typeof body.style === "string" ? body.style : "simple";
    if (!EXPLANATION_STYLES.has(style)) {
      return error(400, "Unknown explanation style.");
    }
    const { data, model } = await callGemini(
      explainPrompt(style, context),
      apiKey,
      configuredModel,
    );
    const explanation = validateExplanation(data);
    if (!explanation) {
      return error(502, "The AI returned an invalid explanation. Please retry.");
    }
    return json(200, { explanation, model });
  }

  if (action === "detect_weaknesses") {
    const { data, model } = await callGemini(
      weaknessPrompt(context),
      apiKey,
      configuredModel,
    );
    const report = validateWeaknessReport(data);
    if (!report) {
      return error(
        502,
        "The AI returned an invalid weakness report. Please retry.",
      );
    }
    return json(200, { report: { ...report, model } });
  }

  return error(400, "Unknown action.");
}

async function handleGeneration(
  body: Json,
  apiKey: string,
  configuredModel: string,
): Promise<Response> {
  const subject = body.subject;
  const classId = body.classId;
  const topic = body.topic;
  const difficulty = body.difficulty;
  const count = body.questionCount;
  const questionType = body.questionType;
  if (
    !hasText(subject, 120) ||
    !hasText(classId, 120) ||
    !hasText(topic, 200) ||
    !hasText(difficulty, 40)
  ) {
    return error(
      400,
      "subject, classId, topic, and difficulty are required.",
    );
  }
  if (typeof count !== "number" || !Number.isInteger(count) || count < 1 || count > 10) {
    return error(400, "questionCount must be an integer from 1 to 10.");
  }
  if (
    questionType !== "mcq" &&
    questionType !== "multipleSelect" &&
    questionType !== "shortAnswer"
  ) {
    return error(400, "Unsupported question type for generation.");
  }

  const optionalFields = {
    sourceQuestion: optionalText(body.sourceQuestion, 4000),
    sourceCorrectAnswer: optionalText(body.sourceCorrectAnswer, 4000),
    sourceStudentAnswer: optionalText(body.sourceStudentAnswer, 4000),
    sourceWhyWrong: optionalText(body.sourceWhyWrong, 4000),
    sourceExplanation: optionalText(body.sourceExplanation, 4000),
  };
  if (Object.values(optionalFields).some((value) => value === null)) {
    return error(400, "Source context fields must be short text.");
  }

  const input: GenerationInput = {
    subject: subject.trim(),
    classId: classId.trim(),
    topic: topic.trim(),
    difficulty: difficulty.trim(),
    questionCount: count,
    questionType,
    ...(optionalFields.sourceQuestion
      ? { sourceQuestion: optionalFields.sourceQuestion }
      : {}),
    ...(optionalFields.sourceCorrectAnswer
      ? { sourceCorrectAnswer: optionalFields.sourceCorrectAnswer }
      : {}),
    ...(optionalFields.sourceStudentAnswer
      ? { sourceStudentAnswer: optionalFields.sourceStudentAnswer }
      : {}),
    ...(optionalFields.sourceWhyWrong
      ? { sourceWhyWrong: optionalFields.sourceWhyWrong }
      : {}),
    ...(optionalFields.sourceExplanation
      ? { sourceExplanation: optionalFields.sourceExplanation }
      : {}),
  };

  const { data, model } = await callGemini(
    generationPrompt(input),
    apiKey,
    configuredModel,
  );
  const questions = validateGeneration(data, input);
  if (!questions) {
    return error(
      502,
      "The AI returned questions in an invalid format. Please retry.",
    );
  }
  return json(200, { questions, model });
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return error(405, "Use POST.");
  }

  try {
    const apiKey = cleanEnvValue(Deno.env.get("GEMINI_API_KEY"));
    if (!apiKey) {
      return error(
        503,
        "The AI service is not configured on the server.",
      );
    }
    const model =
      cleanEnvValue(Deno.env.get("GEMINI_MODEL")) || DEFAULT_GEMINI_MODEL;

    const declaredLength = Number(req.headers.get("content-length") ?? "0");
    if (Number.isFinite(declaredLength) && declaredLength > MAX_BODY_CHARS) {
      return error(413, "The request is too large.");
    }
    const rawBody = await req.text();
    if (rawBody.length > MAX_BODY_CHARS) {
      return error(413, "The request is too large.");
    }

    let parsed: unknown;
    try {
      parsed = JSON.parse(rawBody);
    } catch {
      return error(400, "The request must be valid JSON.");
    }
    if (!isRecord(parsed)) {
      return error(400, "The request must be a JSON object.");
    }

    if (typeof parsed.action === "string") {
      const version =
        typeof parsed.promptVersion === "string"
          ? parsed.promptVersion
          : PROMPT_VERSION;
      if (version !== PROMPT_VERSION) {
        return error(400, "Unsupported prompt version.");
      }
      return await handleAction(parsed.action, parsed, apiKey, model);
    }

    if ("subject" in parsed && "questionType" in parsed) {
      return await handleGeneration(parsed, apiKey, model);
    }

    return error(
      400,
      "Unknown request. Send an action or a question-generation request.",
    );
  } catch (err) {
    if (err instanceof UpstreamError) {
      return error(err.status, err.message);
    }
    console.error("ai function failed", err);
    return error(500, "The AI service failed. Please try again.");
  }
});
