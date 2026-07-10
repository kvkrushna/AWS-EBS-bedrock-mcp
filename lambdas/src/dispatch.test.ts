import { test } from "node:test";
import assert from "node:assert/strict";

// Minimal env so config.ts doesn't throw on import.
process.env.EBS_BASE_URL ??= "https://ebs.example.com";
process.env.EBS_SECRET_ARN ??= "arn:aws:secretsmanager:ap-south-1:0:secret:x";

import { normalizeToolName, resolveTool } from "./dispatch";

test("normalizeToolName strips the AgentCore target prefix", () => {
  assert.equal(normalizeToolName("EbsTools___get_supplier"), "get_supplier");
  assert.equal(normalizeToolName("get_supplier"), "get_supplier");
  assert.equal(normalizeToolName(undefined), undefined);
});

test("resolveTool returns the registered tools", () => {
  assert.equal(resolveTool("EbsTools___get_supplier").name, "get_supplier");
  assert.equal(resolveTool("get_invoice_status").name, "get_invoice_status");
  assert.equal(resolveTool("get_purchase_order").name, "get_purchase_order");
  assert.equal(resolveTool("EbsTools___get_inventory_onhand").name, "get_inventory_onhand");
  assert.equal(resolveTool("get_gl_balance").name, "get_gl_balance");
  assert.equal(resolveTool("EbsTools___get_employee").name, "get_employee");
});

test("resolveTool throws on unknown tool", () => {
  assert.throws(() => resolveTool("EbsTools___nope"), /Unknown tool/);
  assert.throws(() => resolveTool(undefined), /Unknown tool/);
});

test("every tool exposes a name, description and inputSchema", async () => {
  const { tools } = await import("./tools");
  for (const t of tools) {
    assert.ok(t.name && t.description);
    assert.equal((t.inputSchema as any).type, "object");
  }
});
