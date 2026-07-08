import { config } from "../common/config";
import { logger } from "../common/logger";
import { tools, toolsByName } from "../tools";

/**
 * Stateless MCP (Model Context Protocol) request handler over JSON-RPC 2.0.
 *
 * Implements the request/response subset an MCP client (e.g. Bedrock AgentCore
 * Gateway acting as an MCP target) needs:
 *   - initialize
 *   - tools/list
 *   - tools/call
 * and accepts the `notifications/initialized` notification.
 *
 * This is deliberately stateless (no SSE sessions), which fits Lambda + API
 * Gateway request/response invocation.
 */

const PROTOCOL_VERSION = "2025-06-18";

export interface JsonRpcRequest {
  jsonrpc: "2.0";
  id?: string | number | null;
  method: string;
  params?: Record<string, unknown>;
}

export interface JsonRpcResponse {
  jsonrpc: "2.0";
  id: string | number | null;
  result?: unknown;
  error?: { code: number; message: string; data?: unknown };
}

const ERR = {
  parse: -32700,
  invalidRequest: -32600,
  methodNotFound: -32601,
  invalidParams: -32602,
  internal: -32603,
};

function ok(id: JsonRpcResponse["id"], result: unknown): JsonRpcResponse {
  return { jsonrpc: "2.0", id, result };
}

function fail(id: JsonRpcResponse["id"], code: number, message: string, data?: unknown): JsonRpcResponse {
  return { jsonrpc: "2.0", id, error: { code, message, data } };
}

/**
 * Handle a single JSON-RPC request. Returns null for notifications (no id),
 * which must produce no HTTP response body.
 */
export async function handleRpc(
  req: JsonRpcRequest,
  correlationId: string,
): Promise<JsonRpcResponse | null> {
  const id = req.id ?? null;

  if (req.jsonrpc !== "2.0" || typeof req.method !== "string") {
    return fail(id, ERR.invalidRequest, "Invalid JSON-RPC 2.0 request");
  }

  // Notifications (no id) — acknowledge silently.
  if (req.id === undefined || req.id === null) {
    if (req.method.startsWith("notifications/")) return null;
  }

  switch (req.method) {
    case "initialize":
      return ok(id, {
        protocolVersion: PROTOCOL_VERSION,
        capabilities: { tools: { listChanged: false } },
        serverInfo: { name: config.serverName, version: config.serverVersion },
      });

    case "ping":
      return ok(id, {});

    case "tools/list":
      return ok(id, {
        tools: tools.map((t) => ({
          name: t.name,
          description: t.description,
          inputSchema: t.inputSchema,
        })),
      });

    case "tools/call": {
      const params = (req.params ?? {}) as { name?: string; arguments?: Record<string, unknown> };
      const tool = params.name ? toolsByName[params.name] : undefined;
      if (!tool) {
        return fail(id, ERR.invalidParams, `Unknown tool: ${params.name ?? "(none)"}`);
      }
      try {
        const result = await tool.handler(params.arguments ?? {}, correlationId);
        // MCP tool result: content blocks. We return the structured JSON as text.
        return ok(id, {
          content: [{ type: "text", text: JSON.stringify(result.data) }],
          isError: false,
        });
      } catch (err) {
        const message = err instanceof Error ? err.message : String(err);
        logger.error("tool_call_failed", { correlationId, tool: tool.name, message });
        // Tool-level errors are reported inside the result per MCP, not as RPC errors.
        return ok(id, {
          content: [{ type: "text", text: `Tool error: ${message}` }],
          isError: true,
        });
      }
    }

    default:
      return fail(id, ERR.methodNotFound, `Method not found: ${req.method}`);
  }
}

export { ERR as JsonRpcErrorCodes };
