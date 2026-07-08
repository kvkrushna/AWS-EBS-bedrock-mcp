import { Tool } from "./types";
import { ebsClient } from "../ebs/client";

/**
 * Retrieve a purchase order header, lines and approval status.
 */
export const getPurchaseOrder: Tool = {
  name: "get_purchase_order",
  description:
    "Get an Oracle EBS Purchasing (PO) document — header, lines, shipments and " +
    "approval status — by PO number.",
  inputSchema: {
    type: "object",
    properties: {
      poNumber: { type: "string", description: "Purchase order number" },
      operatingUnit: { type: "string", description: "Operating unit / org, if ambiguous" },
    },
    required: ["poNumber"],
    additionalProperties: false,
  },
  async handler(input, correlationId) {
    // TODO: replace with your deployed ISG service alias/method.
    const data = await ebsClient.get(
      "XX_PO_SVC/getPurchaseOrder/",
      {
        poNumber: input.poNumber as string,
        operatingUnit: input.operatingUnit as string | undefined,
      },
      correlationId,
    );
    return { data };
  },
};
