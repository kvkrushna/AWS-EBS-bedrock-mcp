import type { Context } from "aws-lambda";
import { resolveTool } from "./dispatch";
import { logger } from "./common/logger";
import { config } from "./common/config";
import { maskPii } from "./common/pii";

/**
 * AWS Lambda target for Amazon Bedrock AgentCore Gateway.
 *
 * The Gateway (not us) implements the MCP protocol, inbound auth, and transport.
 * It invokes this Lambda for each tool call:
 *   - `event`   = the tool's input arguments (already validated against the
 *                 inputSchema registered with the Gateway).
 *   - the tool name arrives in the Lambda client context under
 *     `context.clientContext.custom.bedrockAgentCoreToolName`
 *     (prefixed with the target name, e.g. "EbsTools___get_supplier").
 *
 * The return value becomes the tool result the Gateway hands back to the agent.
 */
export async function handler(
  event: Record<string, unknown>,
  context: Context,
): Promise<unknown> {
  const correlationId = context.awsRequestId;
  const custom = (context.clientContext?.custom ?? {}) as Record<string, string>;
  const rawName = custom.bedrockAgentCoreToolName ?? custom.toolName;

  const tool = resolveTool(rawName);
  logger.info("tool_invoke", { correlationId, tool: tool.name });

  const result = await tool.handler(event ?? {}, correlationId);
  return config.maskPii ? maskPii(result.data) : result.data;
}