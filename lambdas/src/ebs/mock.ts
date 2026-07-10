/**
 * Mock ISG responses for dev/test when EBS_MOCK=true.
 * Fixtures mirror the XX_* service paths used in lambdas/src/tools/*.
 */

type Query = Record<string, string | number | undefined>;

const SUPPLIERS = [
  {
    supplierNumber: "1001",
    supplierName: "ACME Corp",
    status: "Active",
    paymentTerms: "Net 30",
    sites: [{ siteName: "ACME HQ", country: "US" }],
  },
  {
    supplierNumber: "2002",
    supplierName: "Globex Industries",
    status: "Active",
    paymentTerms: "Net 45",
    sites: [{ siteName: "Globex Main", country: "US" }],
  },
];

const INVOICES = [
  {
    invoiceNumber: "INV-100",
    supplierNumber: "1001",
    status: "Validated",
    approvalStatus: "Approved",
    paymentStatus: "Not Paid",
    amount: 1250.0,
    currency: "USD",
    holds: [],
  },
];

const PURCHASE_ORDERS = [
  {
    poNumber: "12345",
    operatingUnit: "US_OU",
    status: "Approved",
    buyer: "Jane Buyer",
    lines: [{ lineNum: 1, item: "WIDGET-01", quantity: 100, unitPrice: 12.5 }],
  },
];

const INVENTORY = [
  { itemNumber: "ITEM-ABC", organizationCode: "M1", subinventory: "MAIN", onhandQty: 250, uom: "EA" },
];

const GL_BALANCES = [
  {
    account: "01-000-4110-0000",
    period: "JAN-26",
    ledger: "Primary",
    periodToDate: 45230.12,
    yearToDate: 45230.12,
    currency: "USD",
  },
];

const EMPLOYEES = [
  {
    employeeNumber: "E1001",
    employeeName: "Alex Morgan",
    organization: "Finance",
    position: "Financial Analyst",
    supervisor: "Sam Director",
  },
];

function matchText(value: string | undefined, candidate: string): boolean {
  if (!value) return true;
  return candidate.toLowerCase().includes(value.toLowerCase());
}

function notFound(servicePath: string, query: Query): never {
  throw new Error(`Mock EBS: no record for ${servicePath} (${JSON.stringify(query)})`);
}

export function mockEbsGet(servicePath: string, query: Query = {}): unknown {
  const path = servicePath.replace(/^\/+/, "");

  if (path.startsWith("XX_SUPPLIER_SVC/getSupplier")) {
    const hit = SUPPLIERS.find(
      (s) =>
        matchText(query.supplierNumber as string | undefined, s.supplierNumber) &&
        matchText(query.supplierName as string | undefined, s.supplierName),
    );
    if (!hit) notFound(path, query);
    return hit;
  }

  if (path.startsWith("XX_AP_INVOICE_SVC/getInvoiceStatus")) {
    const hit = INVOICES.find(
      (i) =>
        matchText(query.invoiceNumber as string | undefined, i.invoiceNumber) &&
        matchText(query.supplierNumber as string | undefined, i.supplierNumber),
    );
    if (!hit) notFound(path, query);
    return hit;
  }

  if (path.startsWith("XX_PO_SVC/getPurchaseOrder")) {
    const hit = PURCHASE_ORDERS.find(
      (p) =>
        matchText(query.poNumber as string | undefined, p.poNumber) &&
        matchText(query.operatingUnit as string | undefined, p.operatingUnit),
    );
    if (!hit) notFound(path, query);
    return hit;
  }

  if (path.startsWith("XX_INV_SVC/getOnhand")) {
    const hit = INVENTORY.find(
      (i) =>
        matchText(query.itemNumber as string | undefined, i.itemNumber) &&
        matchText(query.organizationCode as string | undefined, i.organizationCode ?? "") &&
        matchText(query.subinventory as string | undefined, i.subinventory ?? ""),
    );
    if (!hit) notFound(path, query);
    return hit;
  }

  if (path.startsWith("XX_GL_SVC/getBalance")) {
    const hit = GL_BALANCES.find(
      (g) =>
        matchText(query.account as string | undefined, g.account) &&
        matchText(query.period as string | undefined, g.period) &&
        matchText(query.ledger as string | undefined, g.ledger),
    );
    if (!hit) notFound(path, query);
    return hit;
  }

  if (path.startsWith("XX_HR_SVC/getEmployee")) {
    const hit = EMPLOYEES.find(
      (e) =>
        matchText(query.employeeNumber as string | undefined, e.employeeNumber) &&
        matchText(query.employeeName as string | undefined, e.employeeName),
    );
    if (!hit) notFound(path, query);
    return hit;
  }

  throw new Error(`Mock EBS: unhandled service path ${path}`);
}

export function mockEbsPost(servicePath: string, body: unknown): unknown {
  return mockEbsGet(servicePath, (body ?? {}) as Query);
}
