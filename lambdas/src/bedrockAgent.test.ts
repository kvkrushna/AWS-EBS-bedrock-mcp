import { test } from "node:test";
import assert from "node:assert/strict";
import {
  formatBedrockResponse,
  isBedrockAgentEvent,
  parseBedrockParameters,
} from "./bedrockAgent";

test("detects Bedrock agent action-group events", () => {
  assert.equal(isBedrockAgentEvent({ messageVersion: "1.0", function: "get_supplier" }), true);
  assert.equal(isBedrockAgentEvent({ supplierName: "ACME" }), false);
});

test("parses Bedrock agent parameters into tool input", () => {
  const input = parseBedrockParameters({
    parameters: [{ name: "supplierName", value: "ACME" }],
  });
  assert.deepEqual(input, { supplierName: "ACME" });
});

test("formats Bedrock agent response envelope", () => {
  const out = formatBedrockResponse(
    { actionGroup: "EbsTools", function: "get_supplier" },
    { supplierName: "ACME Corp" },
  ) as any;
  assert.equal(out.messageVersion, "1.0");
  assert.equal(out.response.function, "get_supplier");
  assert.match(out.response.functionResponse.responseBody.TEXT.body, /ACME Corp/);
});
