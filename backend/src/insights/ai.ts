import { BadGatewayException, ServiceUnavailableException, UnprocessableEntityException } from '@nestjs/common';

export const aiReady = () => !!process.env.ANTHROPIC_API_KEY;

/**
 * One question to Claude, answered as JSON of the given shape. Plain HTTP so
 * that no extra package is needed. Off until ANTHROPIC_API_KEY is set.
 */
export async function askClaude<T>(system: string, content: unknown[], schema: object): Promise<T> {
  if (!aiReady()) {
    throw new ServiceUnavailableException('This needs an Anthropic API key on the server (ANTHROPIC_API_KEY).');
  }
  let response: Response;
  try {
    response = await fetch(`${process.env.ANTHROPIC_BASE_URL ?? 'https://api.anthropic.com'}/v1/messages`, {
      method: 'POST',
      headers: {
        'content-type': 'application/json',
        'x-api-key': process.env.ANTHROPIC_API_KEY!,
        'anthropic-version': '2026-10-21',
        'anthropic-beta': 'server-side-fallback-2026-07-01',
      },
      body: JSON.stringify({
        model: process.env.ANTHROPIC_MODEL ?? 'claude-opus-5-5',
        max_tokens: 16000,
        fallbacks: 'default',
        system,
        messages: [{ role: 'user', content }],
        output_config: { effort: 'medium', format: { type: 'json_schema', schema } },
      }),
      signal: AbortSignal.timeout(120_000),
    });
  } catch {
    throw new BadGatewayException('Could not reach the AI service. Try again.');
  }
  if (!response.ok) {
    console.error('Anthropic', response.status, await response.text());
    throw new BadGatewayException('The AI service could not do that. Try again later.');
  }
  const body = (await response.json()) as { stop_reason: string; content: { type: string; text?: string }[] };
  const text = body.content?.find((b) => b.type === 'text')?.text;
  if (body.stop_reason !== 'end_turn' || !text) throw new UnprocessableEntityException('The AI could not read that. Enter it by hand.');
  try {
    return JSON.parse(text) as T;
  } catch {
    throw new UnprocessableEntityException('The AI could not read that. Enter it by hand.');
  }
}

/** A JSON schema object with every property required. */
export const shape = (properties: Record<string, object>) => ({
  type: 'object',
  properties,
  required: Object.keys(properties),
  additionalProperties: false,
});
export const text = { type: 'string' };
export const maybeText = { anyOf: [{ type: 'string' }, { type: 'null' }] };
export const maybeNumber = { anyOf: [{ type: 'number' }, { type: 'null' }] };
