import { Tool } from "./types";
import { ebsClient } from "../ebs/client";

/**
 * Retrieve on-hand inventory quantity for an item, optionally by organization.
 */
export const getInventoryOnhand: Tool = {
  name: "get_inventory_onhand",
  description:
    "Get Oracle EBS Inventory (INV) on-hand quantity for an item, optionally " +
    "scoped to an inventory organization or subinventory.",
  inputSchema: {
    type: "object",
    properties: {
      itemNumber: { type: "string", description: "Inventory item number" },
      organizationCode: { type: "string", description: "Inventory org code, e.g. M1" },
      subinventory: { type: "string", description: "Subinventory code, if scoping" },
    },
    required: ["itemNumber"],
    additionalProperties: false,
  },
  async handler(input, correlationId) {
    // TODO: replace with your deployed ISG service alias/method.
    const data = await ebsClient.get(
      "XX_INV_SVC/getOnhand/",
      {
        itemNumber: input.itemNumber as string,
        organizationCode: input.organizationCode as string | undefined,
        subinventory: input.subinventory as string | undefined,
      },
      correlationId,
    );
    return { data };
  },
};