-- Owners who ignore an owed refund past refund_by (3 days after the notice) are suspended automatically.
-- late_suspended_at marks the booking so an admin reinstatement is not undone by the next run.

alter table public.bookings add column if not exists late_suspended_at timestamptz;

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

revoke all on function public.suspend_owners_late_refunds() from public, anon, authenticated;

create or replace function public.notify_owner_status()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
begin
  if new.owner_status is distinct from old.owner_status then
    if new.owner_status = 'approved' and old.owner_status = 'rejected' then
      perform public.notify(new.id, 'Owner account reinstated',
        'Your IpilGo owner account is active again. Open each listing and save it to send it back for review.', 'owner_status');
    elsif new.owner_status = 'approved' then
      perform public.notify(new.id, 'Owner account approved',
        'Welcome to IpilGo! You can now set up your destination in the owner app.', 'owner_status');
    elsif new.owner_status = 'rejected' and old.owner_status = 'approved' then
      update public.destinations
         set status = 'rejected',
             review_note = 'The owner account was suspended by the IpilGo admin.'
       where owner_id = new.id and status <> 'rejected';
      if current_setting('ipilgo.late_refund_suspend', true) = 'on' then
        perform public.notify(new.id, 'Owner account suspended',
          'You did not send an owed refund within 3 days, so your account was suspended and your listings are hidden. Send the refund, then contact the IpilGo team to reopen your account.', 'owner_status');
      else
        perform public.notify(new.id, 'Owner account suspended',
          'Your IpilGo owner account was suspended and your listings are hidden from tourists. Contact the IpilGo team for details.', 'owner_status');
      end if;
    elsif new.owner_status = 'rejected' then
      perform public.notify(new.id, 'Owner application declined',
        'Your owner application was not approved. Contact the IpilGo team for details.', 'owner_status');
    end if;
  end if;
  return new;
end;
$function$;

-- Owner refund notices now warn about the suspension (only the two refund sentences changed).
create or replace function public.notify_booking_changes()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_dest text;
  v_date text;
  v_ref text := 'IPG-' || to_char(new.created_at at time zone 'Asia/Manila', 'YYYY') || '-' ||
    upper(left(replace(new.id::text, '-', ''), 6));
  v_reason text := coalesce(' Reason: ' || regexp_replace(nullif(trim(new.cancel_reason), ''), '([^.!?])$', '\1.'), '');
  v_actor uuid := (select auth.uid());
  by_admin boolean := tg_op = 'UPDATE' and v_actor is not null and public.has_role('admin');
  by_owner boolean := tg_op = 'UPDATE' and v_actor is not null and v_actor = new.owner_id;
  by_tourist boolean := tg_op = 'UPDATE' and v_actor is not null and v_actor = new.tourist_id;
  v_who text := coalesce(new.contact_name, 'A tourist');
  v_kept numeric;
  v_title text;
  v_body text;
begin
  select name into v_dest from public.destinations where id = new.destination_id;
  v_date := to_char(new.booking_date, 'FMMonth FMDD, YYYY');

  if tg_op = 'INSERT' then
    perform public.notify(new.owner_id, 'New booking request',
      v_who || ' wants to book ' || coalesce(v_dest, 'your spot') ||
      ' on ' || v_date || ' (' || new.num_guests || ' guest' || case when new.num_guests > 1 then 's' else '' end ||
      '). Confirm or decline within 24 hours.',
      'booking_request');
    return new;
  end if;

  if new.status is distinct from old.status then
    v_title := case new.status
      when 'confirmed' then 'Booking confirmed'
      when 'rejected' then 'Booking declined'
      when 'cancelled' then 'Booking cancelled'
      when 'completed' then 'Trip completed'
      else 'Booking updated'
    end;

    if new.status = 'confirmed' then
      v_body := 'Your booking at ' || coalesce(v_dest, 'your destination') || ' on ' || v_date || ' was confirmed.' ||
        case when new.pay_by is not null
          then ' Pay the ₱' || new.deposit_amount || ' down payment by GCash before ' ||
               to_char(new.pay_by at time zone 'Asia/Manila', 'FMMon FMDD, FMHH12:MI AM') || ' to keep it.'
          else '' end;
    elsif new.status = 'rejected' then
      v_body := 'Sorry, your booking at ' || coalesce(v_dest, 'your destination') || ' on ' || v_date || ' was declined' ||
        case when by_admin then ' by IpilGo.' else '.' end || v_reason;
    elsif new.status = 'cancelled' then
      v_kept := new.amount_paid - new.refund_amount;
      v_body := case
          when by_tourist then 'You cancelled your booking at ' || coalesce(v_dest, 'your destination') || ' on ' || v_date || '.'
          else 'Your booking at ' || coalesce(v_dest, 'your destination') || ' on ' || v_date || ' was cancelled' ||
            case when by_admin then ' by IpilGo.' when by_owner then ' by the owner.' else '.' end || v_reason
        end ||
        case when by_tourist and v_kept > 0
          then ' The ₱' || v_kept || ' down payment is not refunded.' else '' end;
    elsif new.status = 'completed' then
      v_body := 'Thanks for visiting ' || coalesce(v_dest, 'Ipil') || '! You can now leave a review.';
    else
      v_body := 'Your booking at ' || coalesce(v_dest, 'your destination') || ' was updated.';
    end if;

    perform public.notify(new.tourist_id, v_title,
      v_body || case when new.refund_due and not old.refund_due
        then ' The owner will send ₱' || new.refund_amount || ' back to your GCash within 3 days.' else '' end,
      'booking_status');

    if new.status in ('rejected', 'cancelled') and not by_owner then
      perform public.notify(new.owner_id,
        case when by_admin and new.status = 'rejected' then 'Booking declined by IpilGo'
             when by_admin then 'Booking cancelled by IpilGo'
             when by_tourist then 'Booking cancelled by the tourist'
             else 'Booking closed' end,
        'The ' || v_date || ' booking of ' || v_who || ' at ' || coalesce(v_dest, 'your spot') || ' (' || v_ref || ') was ' ||
        case when by_admin and new.status = 'rejected' then 'declined by the IpilGo admin.' || v_reason
             when by_admin then 'cancelled by the IpilGo admin.' || v_reason
             when by_tourist then 'cancelled by the tourist.' ||
               case when new.amount_paid - new.refund_amount > 0
                 then ' You keep the ₱' || (new.amount_paid - new.refund_amount) || ' down payment.' else '' end
             else 'closed.' || v_reason end ||
        ' The date is free again.' ||
        case when new.refund_due and not old.refund_due
          then ' Send ₱' || new.refund_amount || ' back to the tourist''s GCash within 3 days, then tap "I''ve refunded". If you do not, your account is suspended.'
          else '' end,
        'booking_status');
    elsif new.status = 'cancelled' and by_owner and new.refund_due and not old.refund_due then
      perform public.notify(new.owner_id, 'Refund needed',
        'Send ₱' || new.refund_amount || ' back to ' || v_who || '''s GCash for the ' || v_date ||
        ' booking (' || v_ref || ') within 3 days, then tap "I''ve refunded". If you do not, your account is suspended.',
        'payment');
    end if;
  end if;

  if new.paid_claimed_at is not null and old.paid_claimed_at is null then
    perform public.notify(new.owner_id, 'Check your GCash',
      v_who || ' says they paid the ₱' || (new.deposit_amount - new.amount_paid) || ' down payment for the ' ||
      v_date || ' booking (' || v_ref || '). Check your GCash, then tap Received or Not received.',
      'payment');
  end if;

  if old.paid_claimed_at is not null and new.paid_claimed_at is null
     and new.amount_paid = old.amount_paid and new.status = 'confirmed' then
    perform public.notify(new.tourist_id, 'Payment not received',
      'The owner of ' || coalesce(v_dest, 'your booking') || ' did not find your ₱' ||
      (new.deposit_amount - new.amount_paid) || ' GCash payment (' || v_ref || '). Check your GCash history, then pay again before ' ||
      to_char(new.pay_by at time zone 'Asia/Manila', 'FMMon FMDD, FMHH12:MI AM') || '.',
      'payment');
  end if;

  if new.amount_paid > old.amount_paid then
    if v_actor = new.owner_id and old.paid_claimed_at is not null then
      perform public.notify(new.tourist_id,
        case when new.payment_status = 'paid' then 'Payment received' else 'Down payment received' end,
        'The owner received your ₱' || (new.amount_paid - old.amount_paid) || ' for ' || coalesce(v_dest, 'your booking') ||
        ' on ' || v_date || ' (' || v_ref || ').' ||
        case when new.amount_paid >= new.total_amount then ' Your booking is fully paid.'
             else ' Pay the remaining ₱' || (new.total_amount - new.amount_paid) || ' at the spot.' end,
        'payment');
    elsif v_actor = new.owner_id then
      perform public.notify(new.tourist_id, 'Cash payment recorded',
        coalesce(v_dest, 'The owner') || ' recorded ₱' || (new.amount_paid - old.amount_paid) ||
        ' cash from you for your ' || v_date || ' booking (' || v_ref || ').' ||
        case when new.amount_paid >= new.total_amount then ' Your booking is fully paid.'
             else ' Remaining balance: ₱' || (new.total_amount - new.amount_paid) || '.' end,
        'payment');
    end if;
  end if;

  if new.refunded_at is not null and old.refunded_at is null then
    perform public.notify(new.tourist_id, 'Refund sent',
      'The owner sent ₱' || new.refund_amount || ' for your ' || coalesce(v_dest, 'Ipil') ||
      ' booking (' || v_ref || ') back to your GCash. Check your GCash.',
      'payment');
  end if;
  return new;
end;
$function$;

select cron.schedule('suspend-owners-late-refunds', '5 * * * *', 'select public.suspend_owners_late_refunds()');
