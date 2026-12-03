-- An owner who also uses the tourist app deactivates the tourist side only (user decision
-- 2026-12-03): their tourist bookings are cancelled and they leave the tourist app (signing
-- up there again brings them back, join_as_tourist). Their owner account and spots stay live.
create or replace function public.leave_tourist_app()
 returns void
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  me uuid := (select auth.uid());
  today date := (now() at time zone 'Asia/Manila')::date;
begin
  if me is null then
    raise exception 'Not signed in';
  end if;
  if exists (select 1 from public.bookings where tourist_id = me and status in ('pending', 'confirmed')
             and booking_date >= today and (amount_paid > 0 or paid_claimed_at is not null)) then
    raise exception 'You paid for an upcoming booking. Cancel it first so any refund reaches you.';
  end if;
  update public.bookings set status = 'cancelled', cancel_reason = 'The tourist closed their IpilGo account.'
   where tourist_id = me and status in ('pending', 'confirmed') and booking_date >= today;
  update public.profiles set tourist_joined_at = null where id = me;
end;
$function$;

revoke execute on function public.leave_tourist_app() from public, anon;
grant execute on function public.leave_tourist_app() to authenticated;
