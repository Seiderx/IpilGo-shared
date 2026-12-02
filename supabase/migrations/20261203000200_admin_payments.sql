-- Admin side of IpilGo's PayMongo QR payments (admin Payments page):
--   admin_match_receipts   PayMongo CSV invoice numbers -> receipts matched; receipts
--                          from up to the CSV's last day that are not in it -> fake
--   admin_record_payout    one owner's matched, unpaid down payments -> one payout
--                          (minus the PayMongo fee), owner notified
--   admin_mark_refunded    IpilGo sent a refund from PayMongo -> booking refunded,
--                          tourist notified

create or replace function public.admin_match_receipts(p_invoices text[], p_until date)
 returns jsonb
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_matched int;
  v_fake int;
begin
  if not public.has_role('admin') then
    raise exception 'Admins only';
  end if;

  update public.payment_receipts
     set status = 'matched', matched_at = now()
   where status in ('verified', 'fake') and invoice_no = any (p_invoices);
  get diagnostics v_matched = row_count;

  -- Passed the AI check but PayMongo never received it: a fake receipt.
  update public.payment_receipts
     set status = 'fake', reason = 'Not found in PayMongo payments'
   where status = 'verified'
     and (created_at at time zone 'Asia/Manila')::date <= p_until
     and not (invoice_no = any (p_invoices));
  get diagnostics v_fake = row_count;

  return jsonb_build_object('matched', v_matched, 'fake', v_fake);
end;
$function$;

create or replace function public.admin_record_payout(p_owner uuid, p_note text default null)
 returns uuid
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_ids uuid[];
  v_gross numeric(10, 2);
  v_fee numeric(10, 2);
  v_id uuid;
begin
  if not public.has_role('admin') then
    raise exception 'Admins only';
  end if;

  -- Only money PayMongo confirmed (receipt matched in the CSV), not refunded.
  select array_agg(bp.id), coalesce(sum(bp.amount), 0)
    into v_ids, v_gross
    from public.booking_payments bp
    join public.bookings b on b.id = bp.booking_id
    join public.payment_receipts r on r.id = bp.receipt_id
   where b.owner_id = p_owner
     and bp.method = 'paymongo_qr' and bp.kind <> 'refund' and bp.payout_id is null
     and r.status = 'matched'
     and not b.refund_due and b.refunded_at is null;
  if v_gross <= 0 then
    raise exception 'Nothing to pay this owner yet';
  end if;

  select round(v_gross * fee_pct / 100, 2) into v_fee from public.payment_settings where id;
  insert into public.owner_payouts (owner_id, gross, fee, net, sent_by, note)
  values (p_owner, v_gross, v_fee, v_gross - v_fee, auth.uid(), nullif(trim(p_note), ''))
  returning id into v_id;
  update public.booking_payments set payout_id = v_id where id = any (v_ids);

  perform public.notify(p_owner, 'Payout sent',
    'IpilGo sent you ₱' || (v_gross - v_fee) || ' (₱' || v_gross || ' minus the ₱' || v_fee || ' PayMongo fee).',
    'payment', null::uuid);
  return v_id;
end;
$function$;

create or replace function public.admin_mark_refunded(p_booking_id uuid)
 returns void
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  b public.bookings;
begin
  if not public.has_role('admin') then
    raise exception 'Admins only';
  end if;
  select * into b from public.bookings where id = p_booking_id for update;
  if not found or not b.refund_due or b.refunded_at is not null or b.refund_amount <= 0 then
    raise exception 'There is no refund to send for this booking';
  end if;
  if not exists (select 1 from public.booking_payments where booking_id = b.id and method = 'paymongo_qr') then
    raise exception 'This tourist paid the owner directly, so the owner sends this refund';
  end if;

  insert into public.booking_payments (booking_id, kind, amount, method, recorded_by)
  values (b.id, 'refund', b.refund_amount, 'paymongo_qr', 'system');
  perform set_config('ipilgo.server_write', 'on', true);
  update public.bookings
     set refund_due = false, refunded_at = now(), payment_status = 'refunded'
   where id = b.id;
  perform set_config('ipilgo.server_write', 'off', true);

  perform public.notify(b.tourist_id, 'Refund sent',
    'IpilGo sent your ₱' || b.refund_amount || ' refund back to your GCash.', 'payment', b.id);
end;
$function$;

revoke all on function public.admin_match_receipts(text[], date) from public, anon;
revoke all on function public.admin_record_payout(uuid, text) from public, anon;
revoke all on function public.admin_mark_refunded(uuid) from public, anon;
grant execute on function public.admin_match_receipts(text[], date) to authenticated;
grant execute on function public.admin_record_payout(uuid, text) to authenticated;
grant execute on function public.admin_mark_refunded(uuid) to authenticated;
