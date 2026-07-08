/** A JSON-Schema object describing a tool's input. */
export type JsonSchema = Record<string, unknown>;

export interface ToolResult {
  /** Structured data returned to the agent. */
  data: unknown;
}

export interface Tool {
  name: string;
  description: string;
  inputSchema: JsonSchema;
  handler: (input: Record<string, unknown>, correlationId?: string) => Promise<ToolResult>;
}
