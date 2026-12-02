// Run: node --test supabase/functions/verify-receipt/check.test.ts
import assert from "node:assert/strict";
import { test } from "node:test";
import { checkReceipt, type ReceiptRead } from "./check.ts";

const want = { amount: 150, invoiceNo: "227011", today: "2026-12-03", earliest: "2026-12-02" };
const good: ReceiptRead = {
  is_gcash_receipt: true,
  amount: 150,
  receiver: "Ipilgo",
  date: "2026-12-03",
  invoice_no: "227011",
  reference_no: "123456789",
  looks_edited: false,
};

test("a correct receipt passes", () => assert.equal(checkReceipt(good, want), null));
test("receiver spacing and case do not matter", () =>
  assert.equal(checkReceipt({ ...good, receiver: "IPIL GO Tourism" }, want), null));
test("invoice number with extra prefix still matches its last 6 digits", () =>
  assert.equal(checkReceipt({ ...good, invoice_no: "QRPH-227011" }, want), null));
test("not a GCash receipt fails", () =>
  assert.match(checkReceipt({ ...good, is_gcash_receipt: false }, want)!, /GCash receipt/));
test("edited receipt fails", () => assert.match(checkReceipt({ ...good, looks_edited: true }, want)!, /edited/));
test("wrong amount fails", () => assert.match(checkReceipt({ ...good, amount: 15 }, want)!, /₱15\.00/));
test("missing amount fails", () => assert.match(checkReceipt({ ...good, amount: null }, want)!, /no amount/));
test("paid to someone else fails", () => assert.match(checkReceipt({ ...good, receiver: "Juan D." }, want)!, /not sent to IpilGo/));
test("receipt from before the booking was confirmed fails", () =>
  assert.match(checkReceipt({ ...good, date: "2026-12-01" }, want)!, /date/));
test("future date fails", () => assert.match(checkReceipt({ ...good, date: "2026-12-04" }, want)!, /date/));
test("typed invoice must match the receipt", () =>
  assert.match(checkReceipt(good, { ...want, invoiceNo: "999999" })!, /invoice number/));
test("no typed invoice: the one read from the receipt is enough", () =>
  assert.equal(checkReceipt(good, { ...want, invoiceNo: undefined }), null));
test("invoice not visible fails", () =>
  assert.match(checkReceipt({ ...good, invoice_no: null }, { ...want, invoiceNo: undefined })!, /not visible/));
