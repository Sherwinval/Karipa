import { withinDeadline } from './deadline.js';

export class GroqServiceError extends Error {
  public readonly code: string;
  public readonly statusCode: number;

  constructor(message: string, code: string, statusCode: number = 503, options?: ErrorOptions) {
    super(message, options);
    this.name = 'GroqServiceError';
    this.code = code;
    this.statusCode = statusCode;
  }
}

function getApiKey(): string {
  const apiKey = process.env.GROQ_API_KEY?.trim();
  if (!apiKey) {
    throw new GroqServiceError(
      'GROQ_API_KEY environment variable is not set',
      'API_KEY_MISSING',
      500,
    );
  }
  return apiKey;
}

export const MODEL = process.env.GROQ_MODEL?.trim() || 'openai/gpt-oss-20b';
const API_URL = 'https://api.groq.com/openai/v1/chat/completions';
const REQUEST_TIMEOUT_MS = 5_000;
const MAX_RETRIES = 1;

interface GroqUsageMetrics {
  operations: number;
  requests: number;
  successfulRequests: number;
  failedRequests: number;
  retries: number;
  totalLatencyMs: number;
  inputTokens: number;
  outputTokens: number;
  responsesWithTokenUsage: number;
  rateLimitedRequests: number;
}

export const usageMetrics: GroqUsageMetrics = {
  operations: 0,
  requests: 0,
  successfulRequests: 0,
  failedRequests: 0,
  retries: 0,
  totalLatencyMs: 0,
  inputTokens: 0,
  outputTokens: 0,
  responsesWithTokenUsage: 0,
  rateLimitedRequests: 0,
};

export function getGroqUsageMetrics(): GroqUsageMetrics & { averageLatencyMs: number } {
  return {
    ...usageMetrics,
    averageLatencyMs: usageMetrics.operations === 0
      ? 0
      : Number((usageMetrics.totalLatencyMs / usageMetrics.operations).toFixed(1)),
  };
}

export function isGroqEnabled(): boolean {
  return process.env.GROQ_ENABLED?.trim().toLowerCase() !== 'false'
    && Boolean(process.env.GROQ_API_KEY?.trim());
}


function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null;
}

export async function generateJson(
  prompt: string,
  options: {
    temperature: number;
    maxTokens: number;
    systemInstruction?: string;
    timeoutMs?: number;
    totalTimeoutMs?: number;
    maxRetries?: number;
  },
  operation: string,
  schemaName: string,
  schema: Record<string, unknown>,
): Promise<{ text: string; finishReason?: string; inputTokens?: number; outputTokens?: number }> {
  const startedAt = Date.now();
  let retryCount = 0;
  let finishReason: string | undefined;
  const maxRetries = options.maxRetries ?? MAX_RETRIES;
  const deadline = startedAt + (options.totalTimeoutMs ?? Infinity);
  let requestDeadline = deadline;
  const waitToRetry = () => new Promise(resolve =>
    setTimeout(resolve, Math.max(0, Math.min(200, deadline - Date.now()))));
  usageMetrics.operations++;
  try {
    if (process.env.GROQ_ENABLED?.trim().toLowerCase() === 'false') {
      throw new GroqServiceError('Groq assistance is disabled', 'AI_DISABLED', 503);
    }
    const apiKey = getApiKey();
    let response: Response | undefined;
    while (retryCount <= maxRetries) {
      const timeoutMs = Math.min(options.timeoutMs ?? REQUEST_TIMEOUT_MS, deadline - Date.now());
      if (timeoutMs <= 0) throw new DOMException('Operation timed out', 'TimeoutError');
      requestDeadline = Date.now() + timeoutMs;
      usageMetrics.requests++;
      try {
        response = await withinDeadline(fetch(API_URL, {
          method: 'POST',
          headers: {
            Authorization: `Bearer ${apiKey}`,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({
            model: MODEL,
            messages: [
              ...(options.systemInstruction
                ? [{ role: 'system', content: options.systemInstruction }]
                : []),
              { role: 'user', content: prompt },
            ],
            response_format: {
              type: 'json_schema',
              json_schema: { name: schemaName, strict: true, schema },
            },
            temperature: options.temperature,
            max_tokens: options.maxTokens,
          }),
          signal: AbortSignal.timeout(Math.ceil(timeoutMs)),
        }), timeoutMs);
      } catch (error) {
        const mappedError = handleGroqError(error);
        if (retryCount < maxRetries && mappedError.code === 'NETWORK_ERROR') {
          retryCount++;
          usageMetrics.retries++;
          await waitToRetry();
          continue;
        }
        throw mappedError;
      }

      if (response.ok || response.status < 500 || retryCount >= maxRetries) break;
      retryCount++;
      usageMetrics.retries++;
      await waitToRetry();
    }

    if (!response) {
      throw new GroqServiceError('Groq did not return a response', 'INVALID_RESPONSE', 502);
    }
    if (!response.ok) {
      if (response.status === 429) usageMetrics.rateLimitedRequests++;
      throw handleGroqError({ status: response.status });
    }

    let payload: unknown;
    try {
      payload = await withinDeadline(response.json(), Math.max(0, requestDeadline - Date.now()));
    } catch (error) {
      if (error instanceof DOMException && error.name === 'TimeoutError') throw error;
      throw new GroqServiceError('Groq returned an invalid response', 'INVALID_RESPONSE', 502);
    }

    if (!isRecord(payload) || !Array.isArray(payload.choices)) {
      throw new GroqServiceError('Groq returned an invalid response', 'INVALID_RESPONSE', 502);
    }
    const firstChoice = payload.choices[0];
    finishReason = isRecord(firstChoice) && typeof firstChoice.finish_reason === 'string'
      ? firstChoice.finish_reason : undefined;
    if (!isRecord(firstChoice) || !isRecord(firstChoice.message) ||
        typeof firstChoice.message.content !== 'string' || !firstChoice.message.content) {
      if (finishReason === 'length') {
        throw new GroqServiceError('Groq reached its completion token limit before returning JSON', 'INVALID_RESPONSE', 502);
      }
      throw new GroqServiceError('Groq returned an empty response', 'EMPTY_RESPONSE', 502);
    }

    const usage = isRecord(payload.usage) ? payload.usage : undefined;
    const inputTokens = typeof usage?.prompt_tokens === 'number' ? usage.prompt_tokens : undefined;
    const outputTokens = typeof usage?.completion_tokens === 'number' ? usage.completion_tokens : undefined;
    usageMetrics.successfulRequests++;
    if (inputTokens !== undefined && outputTokens !== undefined) {
      usageMetrics.inputTokens += inputTokens;
      usageMetrics.outputTokens += outputTokens;
      usageMetrics.responsesWithTokenUsage++;
    }
    const latencyMs = Date.now() - startedAt;
    usageMetrics.totalLatencyMs += latencyMs;
    console.info(JSON.stringify({
      event: 'groq_request',
      operation,
      model: MODEL,
      success: true,
      latencyMs,
      retries: retryCount,
      inputTokens: inputTokens ?? null,
      outputTokens: outputTokens ?? null,
    }));
    return {
      text: firstChoice.message.content,
      finishReason,
      inputTokens,
      outputTokens,
    };
  } catch (error) {
    const groqError = handleGroqError(error);
    usageMetrics.failedRequests++;
    const latencyMs = Date.now() - startedAt;
    usageMetrics.totalLatencyMs += latencyMs;
    console.warn(JSON.stringify({
      event: 'groq_request',
      operation,
      model: MODEL,
      success: false,
      errorCode: groqError.code,
      finish_reason: finishReason,
      error: finishReason ? groqError.message : undefined,
      latencyMs,
      retries: retryCount,
    }));
    throw groqError;
  }
}

function handleGroqError(error: unknown): GroqServiceError {
  if (error instanceof GroqServiceError) return error;

  if (error instanceof SyntaxError) {
    return new GroqServiceError(
      'Failed to parse Groq response as JSON',
      'INVALID_RESPONSE',
      502,
    );
  }

  const err = isRecord(error) ? error : {};
  const message = typeof err.message === 'string' ? err.message : 'Unknown Groq API error';
  const status = typeof err.status === 'number' ? err.status : undefined;

  if (status === 401 || status === 403) {
    return new GroqServiceError(
      'Invalid Groq API key or insufficient permissions',
      'AUTH_ERROR',
      500,
    );
  }

  if (status === 429) {
    return new GroqServiceError(
      'Groq API rate limit exceeded — please try again later',
      'RATE_LIMIT',
      429,
    );
  }

  if (status === 500 || status === 502 || status === 503 || status === 504) {
    return new GroqServiceError(
      'Groq API is temporarily unavailable',
      'SERVICE_UNAVAILABLE',
      503,
    );
  }

  if (message.toLowerCase().includes('timeout') ||
      message.toLowerCase().includes('deadline') ||
      (isRecord(error) && error.name === 'TimeoutError')) {
    return new GroqServiceError(
      'Groq API request timed out',
      'TIMEOUT',
      504,
    );
  }

  if (error instanceof TypeError || message.toLowerCase().includes('fetch failed') || message.toLowerCase().includes('network')) {
    return new GroqServiceError(
      'Network error while contacting Groq API',
      'NETWORK_ERROR',
      503,
    );
  }

  if (status !== undefined) {
    return new GroqServiceError(
      `Groq API returned HTTP ${status}`,
      'API_ERROR',
      502,
    );
  }

  return new GroqServiceError(
    `Groq API error: ${message}`,
    'UNKNOWN_ERROR',
    502,
  );
}
