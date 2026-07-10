import { randomUUID } from "node:crypto";

import { InvokeHarnessCommand } from "@aws-sdk/client-bedrock-agentcore";

import { resolveHarnessArn, runtimeClient } from "./config";
import { visibleText } from "./visibleText";

export interface ChatRequestBody {
  message: string;
  session_id?: string | null;
}

export function healthPayload() {
  const arn = resolveHarnessArn();
  return {
    status: "ok",
    agentic_core_arn: arn,
    region: process.env.AWS_REGION ?? "ap-south-1",
    guardrails: true,
  };
}

/** Build SSE lines for a chat turn (used by Express and Lambda). */
export async function* chatSseEvents(
  body: ChatRequestBody,
): AsyncGenerator<string, void, unknown> {
  const message = String(body.message ?? "").trim();
  if (!message || message.length > 8000) {
    throw new Error("message required (1–8000 chars)");
  }

  const harnessArn = resolveHarnessArn();
  const sessionId = body.session_id?.trim() || randomUUID();

  yield sseLine({ type: "meta", session_id: sessionId, done: false });

  let buffer = "";
  let lastSent = "";

  const client = runtimeClient();
  const response = await client.send(
    new InvokeHarnessCommand({
      harnessArn,
      runtimeSessionId: sessionId,
      messages: [{ role: "user", content: [{ text: message }] }],
    }),
  );

  const stream = response.stream;
  if (!stream) {
    throw new Error("Agentic Core returned no stream");
  }

  for await (const event of stream) {
    if (event.contentBlockDelta?.delta?.text) {
      buffer += event.contentBlockDelta.delta.text;
      let visible = visibleText(buffer);
      if (lastSent === "" && visible.length > 0) {
        visible = visible.trimStart();
      }
      if (visible.length > lastSent.length) {
        const chunk = visible.slice(lastSent.length);
        lastSent = visible;
        yield sseLine({ type: "delta", text: chunk });
      }
    } else if (event.runtimeClientError) {
      const msg =
        event.runtimeClientError.message ?? "Unknown Agentic Core error";
      yield sseLine({ type: "error", message: msg });
      return;
    }
  }

  const final = visibleText(buffer).trim();
  yield sseLine({ type: "done", text: final, session_id: sessionId });
}

export async function collectChatSse(body: ChatRequestBody): Promise<string> {
  const parts: string[] = [];
  for await (const line of chatSseEvents(body)) {
    parts.push(line);
  }
  return parts.join("");
}

function sseLine(payload: Record<string, unknown>): string {
  return `data: ${JSON.stringify(payload)}\n\n`;
}
