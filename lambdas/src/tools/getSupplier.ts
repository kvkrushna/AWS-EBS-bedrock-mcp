import { Tool } from "./types";
import { ebsClient } from "../ebs/client";

/**
 * Look up a supplier (vendor) in Oracle Payables / Procurement by number or name.
 */
export const getSupplier: Tool = {
  name: "get_supplier",
  description:
    "Look up an Oracle EBS supplier (vendor) by supplier number or name. " +
    "Returns supplier header details including sites and payment terms.",
  inputSchema: {
    type: "object",
    properties: {
      supplierNumber: { type: "string", description: "Exact supplier/vendor number" },
      supplierName: { type: "string", description: "Full or partial supplier name" },
    },
    anyOf: [{ required: ["supplierNumber"] }, { required: ["supplierName"] }],
    additionalProperties: false,
  },
  async handler(input, correlationId) {
    // TODO: replace with your deployed ISG service alias/method, e.g.
    // "XX_SUPPLIER_SVC/getSupplier/". Switch to ebsClient.post(...) if the
    // service is deployed as POST with a JSON body.
    const data = await ebsClient.get(
      "XX_SUPPLIER_SVC/getSupplier/",
      {
        supplierNumber: input.supplierNumber as string | undefined,
        supplierName: input.supplierName as string | undefined,
      },
      correlationId,
    );
    return { data };
  },
};
