import { Tool } from "./types";
import { ebsClient } from "../ebs/client";

/**
 * Look up an employee (HR person) by employee number or name.
 */
export const getEmployee: Tool = {
  name: "get_employee",
  description:
    "Look up an Oracle EBS HR employee by employee number or name. Returns core " +
    "person details (name, org, position, supervisor).",
  inputSchema: {
    type: "object",
    properties: {
      employeeNumber: { type: "string", description: "Exact employee number" },
      employeeName: { type: "string", description: "Full or partial employee name" },
    },
    anyOf: [{ required: ["employeeNumber"] }, { required: ["employeeName"] }],
    additionalProperties: false,
  },
  async handler(input, correlationId) {
    // TODO: replace with your deployed ISG service alias/method.
    const data = await ebsClient.get(
      "XX_HR_SVC/getEmployee/",
      {
        employeeNumber: input.employeeNumber as string | undefined,
        employeeName: input.employeeName as string | undefined,
      },
      correlationId,
    );
    return { data };
  },
};