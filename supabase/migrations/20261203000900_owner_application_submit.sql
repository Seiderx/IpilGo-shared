-- Owner applications (user decision 2026-12-03): every paper is required and the
-- application only reaches the admin once the owner taps Submit and all of it is in.
-- Phone rule (shared with both apps): exactly 11 digits, 09 + a real PH network prefix.

alter table public.profiles add column if not exists valid_id_type text;
alter table public.profiles add column if not exists owner_submitted_at timestamptz;

create or replace function public.is_ph_mobile(p text)
 returns boolean
 language sql
 immutable
 set search_path to ''
as $function$
  select p ~ '^09[0-9]{9}$' and substr(p, 1, 4) = any (array[
    -- Globe / TM
    '0817','0904','0905','0906','0915','0916','0917','0926','0927','0935','0936','0937','0945',
    '0953','0954','0955','0956','0957','0958','0959','0965','0966','0967','0975','0976','0977',
    '0978','0979','0995','0996','0997',
    -- Smart / TNT / Sun
    '0813','0907','0908','0909','0910','0911','0912','0913','0914','0918','0919','0920','0921',
    '0922','0923','0924','0925','0928','0929','0930','0931','0932','0933','0934','0938','0939',
    '0940','0941','0942','0943','0944','0946','0947','0948','0949','0950','0951','0960','0961',
    '0963','0964','0968','0969','0970','0971','0972','0973','0974','0981','0982','0985','0989',
    '0998','0999',
    -- DITO
    '0895','0896','0897','0898','0991','0992','0993','0994'
  ]);
$function$;

create or replace function public.submit_owner_application()
 returns void
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  me uuid := (select auth.uid());
  p public.profiles;
  spot public.destinations;
begin
  select * into p from public.profiles where id = me;
  if p.id is null or p.role <> 'owner' or p.owner_status <> 'pending' then
    raise exception 'Only an owner applicant can send an application.';
  end if;
  if p.valid_id_path is null or p.valid_id_type is null then
    raise exception 'Add your valid ID first.';
  end if;
  if not public.is_ph_mobile(p.phone) then
    raise exception 'Add a valid Philippine mobile number (09XX XXX XXXX).';
  end if;
  select * into spot from public.destinations where owner_id = me order by created_at limit 1;
  if spot.id is null then
    raise exception 'Add your spot first.';
  end if;
  if coalesce(array_length(spot.images, 1), 0) < 1 then
    raise exception 'Add at least one photo of your spot.';
  end if;
  if spot.permit_path is null then
    raise exception 'Add your business permit first.';
  end if;
  perform set_config('ipilgo.submitting', '1', true);
  update public.profiles set owner_submitted_at = now() where id = me;
end;
$function$;

-- Only submit_owner_application() may set the submitted time (owners can edit their own row).
create or replace function public.guard_owner_submitted()
 returns trigger
 language plpgsql
 set search_path to ''
as $function$
begin
  if new.owner_submitted_at is distinct from old.owner_submitted_at
     and coalesce(current_setting('ipilgo.submitting', true), '') <> '1'
     and (select auth.uid()) is not null
     and not public.has_role('admin') then
    raise exception 'Use Submit application to send your application.';
  end if;
  return new;
end;
$function$;

create or replace trigger profiles_guard_owner_submitted before update on public.profiles
  for each row execute function public.guard_owner_submitted();

revoke execute on function public.submit_owner_application() from public, anon;
grant execute on function public.submit_owner_application() to authenticated;

-- Applicants who already sent every paper before this change count as submitted.
update public.profiles p set owner_submitted_at = p.created_at
 where p.role = 'owner' and p.owner_status = 'pending' and p.owner_submitted_at is null
   and p.valid_id_path is not null
   and exists (select 1 from public.destinations d where d.owner_id = p.id and d.permit_path is not null);
