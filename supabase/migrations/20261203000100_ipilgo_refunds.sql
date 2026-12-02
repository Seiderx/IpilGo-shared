-- Down payments paid through IpilGo's PayMongo QR sit with IpilGo, so their
-- refunds are IpilGo's job (sent from PayMongo by the admin), not the owner's.
-- The late-refund auto-suspend and the owner's "mark refunded" skip them.

create or replace function public.suspend_owners_late_refunds()
 returns void
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  r record;
begin
  for r in
    select b.owner_id, array_agg(b.id) as ids
      from public.bookings b
      join public.profiles p on p.id = b.owner_id
     where b.refund_due and b.refunded_at is null and b.refund_amount > 0
       and b.refund_by < now() and b.late_suspended_at is null
       and p.role = 'owner' and p.owner_status = 'approved'
       and not exists (select 1 from public.booking_payments bp
                        where bp.booking_id = b.id and bp.method = 'paymongo_qr')
     group by b.owner_id
  loop
    perform set_config('ipilgo.server_write', 'on', true);
    update public.bookings set late_suspended_at = now() where id = any (r.ids);
    perform set_config('ipilgo.server_write', 'off', true);

    -- notify_owner_status sends the late-refund wording when this flag is on.
    perform set_config('ipilgo.late_refund_suspend', 'on', true);
    update public.profiles set owner_status = 'rejected' where id = r.owner_id;
    perform set_config('ipilgo.late_refund_suspend', 'off', true);

    perform public.notify(b.tourist_id, 'Refund late',
      'The owner did not send your ₱' || b.refund_amount || ' refund on time, so IpilGo suspended their account. Contact the IpilGo team for help.',
      'payment')
      from public.bookings b
     where b.id = any (r.ids);
  end loop;
end;
$function$;

create or replace function public.owner_mark_refunded(p_booking_id uuid)
 returns void
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  b public.bookings;
begin
  select * into b from public.bookings where id = p_booking_id for update;
  if not found or b.owner_id is distinct from auth.uid() then
    raise exception 'Booking not found.';
  end if;
  if not b.refund_due or b.refunded_at is not null or b.refund_amount <= 0 then
    raise exception 'There is no refund to send for this booking.';
  end if;
  if exists (select 1 from public.booking_payments where booking_id = b.id and method = 'paymongo_qr') then
    raise exception 'The tourist paid through IpilGo, so IpilGo sends this refund.';
  end if;

  insert into public.booking_payments (booking_id, kind, amount, method, recorded_by)
  values (p_booking_id, 'refund', b.refund_amount, 'gcash', 'owner');

  perform set_config('ipilgo.server_write', 'on', true);
  update public.bookings
     set refund_due = false,
         refunded_at = now(),
         payment_status = 'refunded'
   where id = p_booking_id;
  perform set_config('ipilgo.server_write', 'off', true);
end;
$function$;
