// Run: node --test supabase/functions/verify-document/check.test.ts
import assert from "node:assert/strict";
import { test } from "node:test";
import { checkId, checkPermit, similarName, type IdRead, type PermitRead } from "./check.ts";

const want = { today: "2026-12-03", spotName: "Sample Boarding House", ownerName: "Juan Dela Cruz" };
const permit: PermitRead = {
  is_business_permit: true,
  municipality: "Municipality of Ipil",
  permit_no: "BP-2026-0001",
  valid_until: "2026-12-31",
  or_no: "1234567",
  business_name: "SAMPLE'S BOARDING HOUSE",
  owner_name: "JUAN JR. DELA CRUZ",
  looks_edited: false,
};

test("a good Ipil permit passes with no warnings", () =>
  assert.deepEqual(checkPermit(permit, want), { ok: true, reason: null, warnings: [] }));
test("a permit from another town fails", () =>
  assert.match(checkPermit({ ...permit, municipality: "Municipality of Kabasalan" }, want).reason!, /Ipil/));
test("an expired permit fails", () =>
  assert.match(checkPermit({ ...permit, valid_until: "2025-12-31" }, want).reason!, /expired/));
test("a permit without an OR No. fails", () =>
  assert.match(checkPermit({ ...permit, or_no: "" }, want).reason!, /OR No/));
test("not a permit fails", () => assert.equal(checkPermit({ ...permit, is_business_permit: false }, want).ok, false));
test("an edited permit fails", () => assert.equal(checkPermit({ ...permit, looks_edited: true }, want).ok, false));
test("an unreadable date fails", () => assert.equal(checkPermit({ ...permit, valid_until: null }, want).ok, false));
test("a different business name only warns", () => {
  const r = checkPermit({ ...permit, business_name: "Other Store" }, want);
  assert.equal(r.ok, true);
  assert.equal(r.warnings.length, 1);
});

const idWant = { today: "2026-12-03", idType: "Driver's License", fullName: "Juan Dela Cruz" };
const id: IdRead = { is_government_id: true, id_type: "Driver's License", full_name: "DELA CRUZ, JUAN", expiry_date: "2028-01-01" };
test("a good ID passes", () => assert.deepEqual(checkId(id, idWant), { ok: true, reason: null, warnings: [] }));
test("an expired ID fails", () => assert.match(checkId({ ...id, expiry_date: "2024-01-01" }, idWant).reason!, /expired/));
test("an ID with no expiry passes", () => assert.equal(checkId({ ...id, expiry_date: null }, idWant).ok, true));
test("not an ID fails", () => assert.equal(checkId({ ...id, is_government_id: false }, idWant).ok, false));
test("names match regardless of order and case", () => assert.ok(similarName("DELA CRUZ, JUAN", "Juan Dela Cruz")));
test("different names do not match", () => assert.ok(!similarName("Maria Santos", "Juan Dela Cruz")));
