import type { Context } from "aws-lambda";
import { resolveTool } from "./dispatch";
import { logger } from "./common/logger";
import { config } from "./common/config";
import { maskPii } from "./common/pii";
import {
  formatBedrockResponse,
  isBedrockAgentEvent,
  parseBedrockParameters,
} from "./bedrockAgent";

/**
 * Dual-mode Lambda entry:
 *  - AgentCore Gateway target: tool args in `event`, name in clientContext.
 *  - Bedrock Agent action group: messageVersion 1.0 event with `function` + `parameters`.
 */
export async function handler(
  event: Record<string, unknown>,
  context: Context,
): Promise<unknown> {
  const correlationId = context.awsRequestId;

  if (isBedrockAgentEvent(event)) {
    const tool = resolveTool(event.function as string);
    logger.info("tool_invoke", { correlationId, tool: tool.name, source: "bedrock-agent" });
    const result = await tool.handler(parseBedrockParameters(event), correlationId);
    const data = config.maskPii ? maskPii(result.data) : result.data;
    return formatBedrockResponse(event, data);
  }

  const custom = (context.clientContext?.custom ?? {}) as Record<string, string>;
  const rawName = custom.bedrockAgentCoreToolName ?? custom.toolName;
  const tool = resolveTool(rawName);
  logger.info("tool_invoke", { correlationId, tool: tool.name, source: "agentcore-gateway" });

  const result = await tool.handler(event ?? {}, correlationId);
  return config.maskPii ? maskPii(result.data) : result.data;
}
