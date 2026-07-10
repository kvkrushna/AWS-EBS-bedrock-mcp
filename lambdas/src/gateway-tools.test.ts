import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

process.env.EBS_BASE_URL ??= "https://ebs.example.com";
process.env.EBS_SECRET_ARN ??= "arn:aws:secretsmanager:ap-south-1:0:secret:x";

import { tools } from "./tools";

type GatewayTool = {
  name: string;
  description: string;
  inputSchema: Record<string, unknown>;
};

function loadGatewayTools(): GatewayTool[] {
  const path = join(__dirname, "../../config/gateway-tools.json");
  return JSON.parse(readFileSync(path, "utf8")) as GatewayTool[];
}

test("gateway-tools.json tool names match the Lambda tool registry", () => {
  const gatewayNames = loadGatewayTools().map((t) => t.name).sort();
  const codeNames = tools.map((t) => t.name).sort();
  assert.deepEqual(gatewayNames, codeNames);
});

test("gateway-tools.json schemas match the Lambda tool inputSchemas", () => {
  const byName = Object.fromEntries(tools.map((t) => [t.name, t]));
  for (const gw of loadGatewayTools()) {
    const code = byName[gw.name];
    assert.ok(code, `missing Lambda tool for gateway entry: ${gw.name}`);
    assert.equal(gw.description, code.description);
    assert.deepEqual(gw.inputSchema, code.inputSchema);
  }
});
