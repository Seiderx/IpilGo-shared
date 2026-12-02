-- One admin account only (advisor: open admin registration is an attack risk).
-- 1. Sign-ups can no longer ask for the admin role: signup_role 'admin' now makes a tourist.
-- 2. No app user (not even an admin) can make an account admin or change admin approval.
--    Only the developer can, from the SQL editor (no signed-in user there).

create or replace function public.handle_new_user()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  signup_role text := new.raw_user_meta_data->>'signup_role';
  wants_owner boolean := signup_role = 'owner';
  uname text := case when wants_owner or new.email_confirmed_at is null then null
                     else nullif(trim(new.raw_user_meta_data->>'username'), '') end;
begin
  insert into public.profiles (id, full_name, username, avatar_url, phone, role, owner_status, admin_status, terms_accepted_at, tourist_joined_at)
  values (
    new.id,
    coalesce(nullif(new.raw_user_meta_data->>'full_name', ''), uname, ''),
    uname,
    new.raw_user_meta_data->>'avatar_url',
    new.raw_user_meta_data->>'phone',
    case when wants_owner then 'owner'::public.user_role else 'tourist'::public.user_role end,
    case when wants_owner then 'pending'::public.owner_approval_status else null end,
    null,
    (new.raw_user_meta_data->>'terms_accepted_at')::timestamptz,
    case when wants_owner then null else now() end
  )
  on conflict (id) do nothing;
  return new;
end;
$function$;

create or replace function public.prevent_role_change()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
begin
  -- The admin role is fixed for every signed-in user, admins included.
  if (select auth.uid()) is not null
     and ((new.role = 'admin') is distinct from (old.role = 'admin')
          or new.admin_status is distinct from old.admin_status) then
    raise exception 'Admin accounts cannot be created or changed from the apps.';
  end if;
  if current_setting('ipilgo.oauth_owner_claim', true) = 'on' then
    return new;
  end if;
  if new.role is distinct from old.role and not public.has_role('admin') then
    raise exception 'Only admins can change user roles';
  end if;
  if new.owner_status is distinct from old.owner_status and not public.has_role('admin') then
    raise exception 'Only admins can change owner approval status';
  end if;
  return new;
end;
$function$;
