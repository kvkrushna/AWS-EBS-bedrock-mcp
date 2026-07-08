import { toolsByName } from "./tools";
import type { Tool } from "./tools/types";

/**
 * AgentCore Gateway prefixes a Lambda-target tool name with the target name
 * using a "___" delimiter, e.g. "EbsTools___get_supplier". Strip that to get
 * the bare tool name we registered.
 */
export function normalizeToolName(raw: string | undefined): string | undefined {
  if (!raw) return undefined;
  const parts = raw.split("___");
  return parts[parts.length - 1];
}

/** Resolve the tool the Gateway asked for, or throw a clear error. */
export function resolveTool(rawName: string | undefined): Tool {
  const name = normalizeToolName(rawName);
  const tool = name ? toolsByName[name] : undefined;
  if (!tool) {
    throw new Error(`Unknown tool: ${rawName ?? "(none)"}`);
  }
  return tool;
}