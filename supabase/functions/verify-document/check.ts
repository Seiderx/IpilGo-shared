// Rules that decide whether an owner's business permit or valid ID passes.
// The AI only reads the photo; these plain rules decide (tested in check.test.ts).
// Hard fails (names included) block the upload, so the admin does not have to compare names;
// only an odd permit number or ID type is left as a warning.

export type PermitRead = {
  is_business_permit?: boolean;
  municipality?: string | null; // e.g. "Municipality of Ipil"
  permit_no?: string | null; // e.g. "BP-2026-0001"
  valid_until?: string | null; // YYYY-MM-DD
  or_no?: string | null; // Official Receipt No.
  business_name?: string | null;
  owner_name?: string | null;
  looks_edited?: boolean;
};

export type IdRead = {
  is_government_id?: boolean;
  id_type?: string | null;
  full_name?: string | null;
  expiry_date?: string | null; // YYYY-MM-DD, null if the ID has none
  looks_edited?: boolean;
};

export type Result = { ok: boolean; reason: string | null; warnings: string[] };

const words = (s: string | null | undefined) =>
  (s ?? "")
    .toLowerCase()
    .replace(/[^a-z0-9 ]/g, " ")
    .split(/\s+/)
    .filter((w) => w.length > 1 && !["the", "of", "and", "jr", "sr"].includes(w));

/** True when at least half the words of the shorter name appear in the longer one. */
export function similarName(a: string | null | undefined, b: string | null | undefined) {
  const x = words(a);
  const y = words(b);
  if (!x.length || !y.length) return false;
  const [short, long] = x.length <= y.length ? [x, y] : [y, x];
  const hits = short.filter((w) => long.some((v) => v.startsWith(w) || w.startsWith(v))).length;
  return hits / short.length >= 0.5;
}

const isDate = (d: string | null | undefined): d is string => /^\d{4}-\d{2}-\d{2}$/.test(d ?? "");

export function checkPermit(r: PermitRead, want: { today: string; spotName: string; ownerName: string }): Result {
  const fail = (reason: string): Result => ({ ok: false, reason, warnings: [] });
  if (!r.is_business_permit) return fail("This does not look like a business permit. Take a clear photo of the whole permit.");
  if (!/ipil/i.test(r.municipality ?? "")) return fail("This permit is not from the Municipality of Ipil.");
  if (r.looks_edited) return fail("This permit looks edited. Take a photo of the original paper.");
  if (!(r.permit_no ?? "").trim()) return fail("The Business Permit No. is not readable. Take a clearer photo.");
  if (!isDate(r.valid_until)) return fail('The "Valid until" date is not readable. Take a clearer photo.');
  if (r.valid_until < want.today) return fail(`This permit expired on ${r.valid_until}. Upload your renewed permit.`);
  if (!(r.or_no ?? "").replace(/\D/g, "")) return fail("The permit has no OR No., so it is not valid yet.");
  if (!similarName(r.business_name, want.spotName)) {
    return fail(`The business name on the permit (${r.business_name ?? "not readable"}) does not match your spot name (${want.spotName}). Use the name on your permit for your spot.`);
  }
  if (!similarName(r.owner_name, want.ownerName)) {
    return fail(`The owner on the permit (${r.owner_name ?? "not readable"}) does not match your name (${want.ownerName || "not set"}). Use the name on your permit in your profile.`);
  }
  const warnings: string[] = [];
  if (!/^BP-?\d{4}-?\d+$/i.test((r.permit_no ?? "").replace(/\s/g, ""))) warnings.push(`Unusual permit number: ${r.permit_no}`);
  return { ok: true, reason: null, warnings };
}

export function checkId(r: IdRead, want: { today: string; idType: string; fullName: string }): Result {
  const fail = (reason: string): Result => ({ ok: false, reason, warnings: [] });
  if (!r.is_government_id) return fail("This does not look like a valid ID. Take a clear photo of the front of your ID.");
  if (r.looks_edited) return fail("This ID looks edited. Take a photo of the real card.");
  if (isDate(r.expiry_date) && r.expiry_date < want.today) return fail(`This ID expired on ${r.expiry_date}. Use an ID that is still valid.`);
  if (!similarName(r.full_name, want.fullName)) {
    return fail(`The name on the ID (${r.full_name ?? "not readable"}) does not match your name (${want.fullName || "not set"}). Use your real name in your profile.`);
  }
  const warnings: string[] = [];
  if (!similarName(r.id_type, want.idType)) warnings.push(`ID looks like: ${r.id_type ?? "not read"}`);
  return { ok: true, reason: null, warnings };
}
