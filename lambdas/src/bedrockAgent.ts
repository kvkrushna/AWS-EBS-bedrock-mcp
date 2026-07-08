/** Bedrock Agent action-group Lambda event/response (messageVersion 1.0). */

export function isBedrockAgentEvent(event: Record<string, unknown>): boolean {
  return event.messageVersion === "1.0" && typeof event.function === "string";
}

export function parseBedrockParameters(event: Record<string, unknown>): Record<string, unknown> {
  const params = (event.parameters ?? []) as Array<{ name: string; value?: string }>;
  const input: Record<string, unknown> = {};
  for (const p of params) {
    if (p.name) input[p.name] = p.value ?? "";
  }
  return input;
}

export function formatBedrockResponse(event: Record<string, unknown>, body: unknown): unknown {
  return {
    messageVersion: "1.0",
    response: {
      actionGroup: event.actionGroup,
      function: event.function,
      functionResponse: {
        responseBody: {
          TEXT: { body: JSON.stringify(body) },
        },
      },
    },
    sessionAttributes: event.sessionAttributes ?? {},
    promptSessionAttributes: event.promptSessionAttributes ?? {},
  };
}
