import { test } from "node:test";
import assert from "node:assert/strict";
import { mockEbsGet } from "./mock";

test("mock supplier lookup returns ACME fixture", () => {
  const data = mockEbsGet("XX_SUPPLIER_SVC/getSupplier/", { supplierName: "ACME" }) as {
    supplierName: string;
  };
  assert.equal(data.supplierName, "ACME Corp");
});

test("mock supplier lookup throws when not found", () => {
  assert.throws(
    () => mockEbsGet("XX_SUPPLIER_SVC/getSupplier/", { supplierName: "NOPE" }),
    /Mock EBS: no record/,
  );
});
