-- Deactivate instead of delete (advisor). Logging in again reactivates the account.
-- Owner deactivates: their spots are hidden from tourists and their upcoming bookings
-- are cancelled with a full refund (owner-side cancel, see booking_refund_rules).
-- Tourist deactivates: blocked while an upcoming booking has money paid.

alter table public.profiles add column if not exists deactivated_at timestamptz;

create or replace function public.owner_is_active(p_owner uuid)
 returns boolean
 language sql
 stable security definer
 set search_path to ''
as $function$
  select p_owner is null
      or not exists (select 1 from public.profiles where id = p_owner and deactivated_at is not null);
$function$;

alter policy "Anyone can view approved destinations" on public.destinations
  using (status = 'approved' and public.owner_is_active(owner_id));

create or replace function public.deactivate_my_account()
 returns integer
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  me uuid := (select auth.uid());
  today date := (now() at time zone 'Asia/Manila')::date;
  n_owner integer := 0;
begin
  if me is null then
    raise exception 'Not signed in';
  end if;
  if exists (select 1 from public.profiles where id = me and role = 'admin') then
    raise exception 'The admin account cannot be deactivated.';
  end if;
  if exists (select 1 from public.bookings where tourist_id = me and status in ('pending', 'confirmed')
             and booking_date >= today and (amount_paid > 0 or paid_claimed_at is not null)) then
    raise exception 'You paid for an upcoming booking. Cancel it first so any refund reaches you.';
  end if;
  if exists (select 1 from public.bookings where owner_id = me and status in ('pending', 'confirmed')
             and booking_date >= today and paid_claimed_at is not null) then
    raise exception 'A tourist says they paid you. Open Bookings and tap Received or Not received first.';
  end if;

  update public.bookings set status = 'cancelled', cancel_reason = 'The tourist closed their IpilGo account.'
   where tourist_id = me and status in ('pending', 'confirmed') and booking_date >= today;

  update public.bookings
     set status = case when status = 'pending' then 'rejected'::public.booking_status else 'cancelled'::public.booking_status end,
         cancel_reason = 'The owner closed their IpilGo account. Any money you paid is refunded in full.'
   where owner_id = me and status in ('pending', 'confirmed') and booking_date >= today;
  get diagnostics n_owner = row_count;

  update public.profiles set deactivated_at = now() where id = me;
  return n_owner;
end;
$function$;

create or replace function public.reactivate_my_account()
 returns void
 language sql
 security definer
 set search_path to ''
as $function$
  update public.profiles set deactivated_at = null where id = (select auth.uid());
$function$;

revoke execute on function public.deactivate_my_account() from public, anon;
revoke execute on function public.reactivate_my_account() from public, anon;
grant execute on function public.deactivate_my_account() to authenticated;
grant execute on function public.reactivate_my_account() to authenticated;
