-- Owner papers are checked by the verify-document edge function (AI reads, plain rules
-- decide). Only that function (service role) or an admin may set the check columns;
-- swapping the photo path from the app clears the check. Submit needs both to pass.

alter table public.profiles add column if not exists valid_id_check jsonb;
alter table public.destinations add column if not exists permit_check jsonb;

create or replace function public.guard_valid_id_check()
 returns trigger
 language plpgsql
 set search_path to ''
as $function$
begin
  if (select auth.uid()) is null or public.has_role('admin') then
    return new;
  end if;
  if new.valid_id_check is distinct from old.valid_id_check then
    raise exception 'Upload the ID in the app so it can be checked.';
  end if;
  if new.valid_id_path is distinct from old.valid_id_path then
    new.valid_id_check := null;
  end if;
  return new;
end;
$function$;

create or replace trigger profiles_guard_valid_id_check before update on public.profiles
  for each row execute function public.guard_valid_id_check();

create or replace function public.guard_permit_check()
 returns trigger
 language plpgsql
 set search_path to ''
as $function$
begin
  if (select auth.uid()) is null or public.has_role('admin') then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.permit_check := null;
    return new;
  end if;
  if new.permit_check is distinct from old.permit_check then
    raise exception 'Upload the permit in the app so it can be checked.';
  end if;
  if new.permit_path is distinct from old.permit_path then
    new.permit_check := null;
  end if;
  return new;
end;
$function$;

create or replace trigger destinations_guard_permit_check before insert or update on public.destinations
  for each row execute function public.guard_permit_check();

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
  if coalesce((p.valid_id_check ->> 'ok')::boolean, false) is not true then
    raise exception 'Upload your valid ID again so it can be checked.';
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
  if coalesce((spot.permit_check ->> 'ok')::boolean, false) is not true then
    raise exception 'Upload your business permit again so it can be checked.';
  end if;
  perform set_config('ipilgo.submitting', '1', true);
  update public.profiles set owner_submitted_at = now() where id = me;
end;
$function$;
