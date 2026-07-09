import type { Context } from "aws-lambda";
import { resolveTool } from "./dispatch";
import { logger } from "./common/logger";
import { config } from "./common/config";
import { maskPii } from "./common/pii";

/**
 * AgentCore Gateway Lambda target entry point.
 * Tool args arrive in `event`; the tool name is in clientContext.
 */
export async function handler(
  event: Record<string, unknown>,
  context: Context,
): Promise<unknown> {
  const correlationId = context.awsRequestId;

  const custom = (context.clientContext?.custom ?? {}) as Record<string, string>;
  const rawName = custom.bedrockAgentCoreToolName ?? custom.toolName;
  const tool = resolveTool(rawName);
  logger.info("tool_invoke", { correlationId, tool: tool.name, source: "agentcore-gateway" });

  const result = await tool.handler(event ?? {}, correlationId);
  return config.maskPii ? maskPii(result.data) : result.data;
}
