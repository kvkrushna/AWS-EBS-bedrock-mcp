import { Tool } from "./types";
import { ebsClient } from "../ebs/client";

/**
 * Retrieve the status, holds and payment state of an AP invoice.
 */
export const getInvoiceStatus: Tool = {
  name: "get_invoice_status",
  description:
    "Get the status of an Oracle EBS Payables (AP) invoice — validation status, " +
    "holds, approval, and payment status — by invoice number and supplier.",
  inputSchema: {
    type: "object",
    properties: {
      invoiceNumber: { type: "string", description: "Supplier invoice number" },
      supplierNumber: { type: "string", description: "Supplier/vendor number" },
    },
    required: ["invoiceNumber"],
    additionalProperties: false,
  },
  async handler(input, correlationId) {
    // TODO: replace with your deployed ISG service alias/method.
    const data = await ebsClient.get(
      "XX_AP_INVOICE_SVC/getInvoiceStatus/",
      {
        invoiceNumber: input.invoiceNumber as string,
        supplierNumber: input.supplierNumber as string | undefined,
      },
      correlationId,
    );
    return { data };
  },
};
