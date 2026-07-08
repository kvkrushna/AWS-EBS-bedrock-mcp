import { Tool } from "./types";
import { getSupplier } from "./getSupplier";
import { getInvoiceStatus } from "./getInvoiceStatus";
import { getPurchaseOrder } from "./getPurchaseOrder";

/** Registry of all EBS tools the MCP server exposes. Add new tools here. */
export const tools: Tool[] = [getSupplier, getInvoiceStatus, getPurchaseOrder];

export const toolsByName: Record<string, Tool> = Object.fromEntries(
  tools.map((t) => [t.name, t]),
);
