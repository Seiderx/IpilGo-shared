// The rules that decide whether a GCash receipt pays a booking. Kept apart from
// the server code so they can be tested on their own (check.test.ts).

/** What the AI read from the receipt screenshot. */
export type ReceiptRead = {
  is_gcash_receipt?: boolean;
  amount?: number | null;
  receiver?: string | null;
  date?: string | null; // YYYY-MM-DD
  invoice_no?: string | null; // "QRPH Invoice No."
  reference_no?: string | null;
  looks_edited?: boolean;
};

export type Expected = {
  amount: number; // down payment still due
  invoiceNo?: string; // 6 digits the tourist typed (older app); newer apps let the AI read it
  today: string; // Manila date, YYYY-MM-DD
  earliest: string; // Manila date the owner confirmed the booking
};

const peso = (n: unknown) =>
  typeof n === "number" ? `₱${n.toLocaleString("en-PH", { minimumFractionDigits: 2, maximumFractionDigits: 2 })}` : "no amount";

/** null = the receipt pays this booking; otherwise the reason shown to the tourist. */
export function checkReceipt(r: ReceiptRead, want: Expected): string | null {
  if (!r.is_gcash_receipt) {
    return "This does not look like a GCash receipt. Upload the receipt screen GCash shows after paying.";
  }
  if (r.looks_edited) return "This receipt looks edited. Upload the original screenshot.";
  if (typeof r.amount !== "number" || Math.abs(r.amount - want.amount) > 0.005) {
    return `The receipt shows ${peso(r.amount)}, but the down payment is ${peso(want.amount)}.`;
  }
  if (!(r.receiver ?? "").toLowerCase().replace(/\s+/g, "").includes("ipilgo")) {
    return "This payment was not sent to IpilGo. Pay the QR shown in the app.";
  }
  const d = r.date ?? "";
  if (!/^\d{4}-\d{2}-\d{2}$/.test(d) || d > want.today || d < want.earliest) {
    return "The receipt date does not match. Pay the QR in the app and upload that receipt.";
  }
  const inv = invoiceOf(r);
  if (!inv) return "The QRPH Invoice No. is not visible. Upload the full receipt screenshot.";
  if (want.invoiceNo && inv !== want.invoiceNo) return "The invoice number you typed does not match the receipt.";
  return null;
}

/** The 6-digit QRPH Invoice No. read from the receipt, or null. */
export function invoiceOf(r: ReceiptRead): string | null {
  const digits = (r.invoice_no ?? "").replace(/\D/g, "");
  return digits.length >= 6 ? digits.slice(-6) : null;
}
