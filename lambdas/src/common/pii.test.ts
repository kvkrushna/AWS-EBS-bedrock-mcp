import { test } from "node:test";
import assert from "node:assert/strict";
import { maskPii } from "./pii";

test("masks email, SSN, card and phone in nested structures", () => {
  const input = {
    supplier: "ACME",
    contact: { email: "jane.doe@acme.com", phone: "415-555-0192" },
    ssn: "123-45-6789",
    card: "4111 1111 1111 1111",
    lines: [{ note: "call bob@x.io" }],
  };
  const out = maskPii(input) as any;
  assert.equal(out.contact.email, "[EMAIL]");
  assert.equal(out.contact.phone, "[PHONE]");
  assert.equal(out.ssn, "[SSN]");
  assert.equal(out.card, "[CARD]");
  assert.equal(out.lines[0].note, "call [EMAIL]");
  assert.equal(out.supplier, "ACME"); // non-PII untouched
});

test("leaves non-PII numbers and values intact", () => {
  const out = maskPii({ poNumber: "12345", qty: 42, active: true }) as any;
  assert.equal(out.poNumber, "12345");
  assert.equal(out.qty, 42);
  assert.equal(out.active, true);
});