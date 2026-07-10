/**
 * AWS Lambda handler — public Chat API (API Gateway HTTP API).
 */
import type {
  APIGatewayProxyEventV2,
  APIGatewayProxyResultV2,
} from "aws-lambda";

import { requireApiKey } from "./auth";
import { collectChatSse, healthPayload } from "./chatStream";
import { corsOrigins } from "./config";

function corsHeaders(): Record<string, string> {
  const origins = corsOrigins();
  return {
    "Access-Control-Allow-Origin": origins[0] ?? "*",
    "Access-Control-Allow-Headers": "content-type,x-api-key",
    "Access-Control-Allow-Methods": "GET,POST,OPTIONS",
  };
}

function json(statusCode: number, body: unknown): APIGatewayProxyResultV2 {
  return {
    statusCode,
    headers: { "Content-Type": "application/json", ...corsHeaders() },
    body: JSON.stringify(body),
  };
}

export async function handler(
  event: APIGatewayProxyEventV2,
): Promise<APIGatewayProxyResultV2> {
  const method = event.requestContext.http.method;
  const path = event.rawPath ?? event.requestContext.http.path;

  if (method === "OPTIONS") {
    return { statusCode: 204, headers: corsHeaders() };
  }

  const authError = requireApiKey(
    (event.headers ?? {}) as Record<string, string | undefined>,
  );
  if (authError) {
    return json(401, { detail: authError });
  }

  if (method === "GET" && path === "/api/health") {
    try {
      return json(200, healthPayload());
    } catch (err) {
      return json(503, {
        detail: err instanceof Error ? err.message : "Agentic Core unavailable",
      });
    }
  }

  if (method === "POST" && path === "/api/chat") {
    let body: { message?: string; session_id?: string | null } = {};
    try {
      body = event.body ? JSON.parse(event.body) : {};
    } catch {
      return json(400, { detail: "Invalid JSON body" });
    }

    try {
      const sseBody = await collectChatSse({
        message: body.message ?? "",
        session_id: body.session_id,
      });
      return {
        statusCode: 200,
        headers: {
          "Content-Type": "text/event-stream",
          "Cache-Control": "no-cache",
          ...corsHeaders(),
        },
        body: sseBody,
      };
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      const code = msg.includes("message required") ? 400 : 503;
      return json(code, { detail: msg });
    }
  }

  return json(404, { detail: "Not found" });
}
