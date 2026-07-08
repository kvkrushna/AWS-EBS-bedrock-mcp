import { Tool } from "./types";
import { ebsClient } from "../ebs/client";

/**
 * Retrieve a General Ledger account balance for an accounting period.
 */
export const getGlBalance: Tool = {
  name: "get_gl_balance",
  description:
    "Get an Oracle EBS General Ledger (GL) account balance for a given accounting " +
    "period and ledger. Returns period-to-date and year-to-date balances.",
  inputSchema: {
    type: "object",
    properties: {
      account: { type: "string", description: "GL account combination or code" },
      period: { type: "string", description: "Accounting period, e.g. JAN-26" },
      ledger: { type: "string", description: "Ledger name, if ambiguous" },
    },
    required: ["account", "period"],
    additionalProperties: false,
  },
  async handler(input, correlationId) {
    // TODO: replace with your deployed ISG service alias/method.
    const data = await ebsClient.get(
      "XX_GL_SVC/getBalance/",
      {
        account: input.account as string,
        period: input.period as string,
        ledger: input.ledger as string | undefined,
      },
      correlationId,
    );
    return { data };
  },
};