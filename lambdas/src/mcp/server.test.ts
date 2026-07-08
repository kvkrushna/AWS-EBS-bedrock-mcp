import { test } from "node:test";
import assert from "node:assert/strict";

// Minimal env so config.ts doesn't throw on import.
process.env.EBS_BASE_URL ??= "https://ebs.example.com";
process.env.EBS_SECRET_ARN ??= "arn:aws:secretsmanager:us-east-1:0:secret:x";

import { handleRpc } from "./server";

test("initialize returns server info and protocol version", async () => {
  const res = await handleRpc({ jsonrpc: "2.0", id: 1, method: "initialize" }, "cid");
  assert.ok(res);
  assert.equal(res!.id, 1);
  const result = res!.result as any;
  assert.ok(result.protocolVersion);
  assert.ok(result.serverInfo.name);
});

test("tools/list returns the EBS tools", async () => {
  const res = await handleRpc({ jsonrpc: "2.0", id: 2, method: "tools/list" }, "cid");
  const result = res!.result as any;
  const names = result.tools.map((t: any) => t.name);
  assert.ok(names.includes("get_supplier"));
  assert.ok(names.includes("get_invoice_status"));
  assert.ok(names.includes("get_purchase_order"));
});

test("tools/call on unknown tool is an invalid params error", async () => {
  const res = await handleRpc(
    { jsonrpc: "2.0", id: 3, method: "tools/call", params: { name: "nope" } },
    "cid",
  );
  assert.equal(res!.error?.code, -32602);
});

test("initialized notification produces no response", async () => {
  const res = await handleRpc({ jsonrpc: "2.0", method: "notifications/initialized" }, "cid");
  assert.equal(res, null);
});

test("unknown method returns method-not-found", async () => {
  const res = await handleRpc({ jsonrpc: "2.0", id: 5, method: "bogus" }, "cid");
  assert.equal(res!.error?.code, -32601);
});
