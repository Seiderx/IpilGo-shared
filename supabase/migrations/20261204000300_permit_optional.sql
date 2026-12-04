-- Defense build: business permit no longer required (no real permit to show). Submit and spot approval need no permit; an uploaded one is still checked and shown to the admin.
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
  perform set_config('ipilgo.submitting', '1', true);
  update public.profiles set owner_submitted_at = now() where id = me;
end;
$function$;

create or replace function public.require_owner_papers()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
begin
  if (select auth.uid()) is null then
    return new;
  end if;
  if tg_table_name = 'profiles' then
    if new.owner_status = 'approved' and old.owner_status = 'pending' and new.valid_id_path is null then
      raise exception 'This owner has not sent a valid ID yet.';
    end if;
  end if;
  return new;
end;
$function$;
