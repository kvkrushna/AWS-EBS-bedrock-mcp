import type { APIGatewayProxyEventV2, APIGatewayProxyResultV2 } from "aws-lambda";
import { randomUUID } from "node:crypto";
import { handleRpc, JsonRpcRequest } from "./mcp/server";
import { logger } from "./common/logger";

/**
 * Lambda entry point. API Gateway (HTTP API) POSTs an MCP JSON-RPC message to
 * /mcp; we parse it, dispatch, and return the JSON-RPC response.
 */
export async function handler(event: APIGatewayProxyEventV2): Promise<APIGatewayProxyResultV2> {
  const correlationId = event.headers?.["x-correlation-id"] ?? randomUUID();

  const respond = (statusCode: number, body: unknown): APIGatewayProxyResultV2 => ({
    statusCode,
    headers: { "content-type": "application/json", "x-correlation-id": correlationId },
    body: body === undefined ? "" : JSON.stringify(body),
  });

  let payload: unknown;
  try {
    const raw = event.isBase64Encoded && event.body
      ? Buffer.from(event.body, "base64").toString("utf8")
      : event.body ?? "";
    payload = JSON.parse(raw);
  } catch {
    return respond(400, {
      jsonrpc: "2.0",
      id: null,
      error: { code: -32700, message: "Parse error" },
    });
  }

  try {
    // Support single request or a JSON-RPC batch.
    if (Array.isArray(payload)) {
      const responses = (
        await Promise.all(payload.map((p) => handleRpc(p as JsonRpcRequest, correlationId)))
      ).filter((r): r is NonNullable<typeof r> => r !== null);
      // All notifications → 202 with no body.
      return responses.length === 0 ? respond(202, undefined) : respond(200, responses);
    }

    const response = await handleRpc(payload as JsonRpcRequest, correlationId);
    return response === null ? respond(202, undefined) : respond(200, response);
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    logger.error("handler_error", { correlationId, message });
    return respond(500, {
      jsonrpc: "2.0",
      id: null,
      error: { code: -32603, message: "Internal error", data: message },
    });
  }
}
