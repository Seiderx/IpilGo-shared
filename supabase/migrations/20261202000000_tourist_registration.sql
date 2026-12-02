-- Each portal needs its own registration, even for the same email.
-- tourist_joined_at = when this account registered in the tourist app
-- (null = never did, so the tourist app does not let it in).

alter table public.profiles add column if not exists tourist_joined_at timestamptz;

-- Existing tourists, and owners who started as tourists (only tourist signups
-- have a username), are already registered.
update public.profiles
  set tourist_joined_at = created_at
  where tourist_joined_at is null
    and (role = 'tourist' or (role = 'owner' and username is not null));

-- New tourist-app signups (email or Google) are registered on creation.
create or replace function public.handle_new_user()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  signup_role text := new.raw_user_meta_data->>'signup_role';
  wants_owner boolean := signup_role = 'owner';
  wants_admin boolean := signup_role = 'admin';
  -- Usernames are a tourist-only signup field, held only once the email is
  -- verified (see handle_user_email_confirmed).
  uname text := case when wants_owner or wants_admin or new.email_confirmed_at is null then null
                     else nullif(trim(new.raw_user_meta_data->>'username'), '') end;
begin
  insert into public.profiles (id, full_name, username, avatar_url, phone, role, owner_status, admin_status, terms_accepted_at, tourist_joined_at)
  values (
    new.id,
    coalesce(nullif(new.raw_user_meta_data->>'full_name', ''), uname, ''),
    uname,
    new.raw_user_meta_data->>'avatar_url',
    new.raw_user_meta_data->>'phone',
    case
      when wants_admin then 'admin'::public.user_role
      when wants_owner then 'owner'::public.user_role
      else 'tourist'::public.user_role
    end,
    case when wants_owner then 'pending'::public.owner_approval_status else null end,
    case when wants_admin then 'pending'::public.owner_approval_status else null end,
    (new.raw_user_meta_data->>'terms_accepted_at')::timestamptz,
    case when wants_owner or wants_admin then null else now() end
  )
  on conflict (id) do nothing;
  return new;
end;
$function$;

-- A Google signup made in the owner app starts as a tourist row and is turned
-- into an owner here; it never registered in the tourist app, so clear it.
create or replace function public.complete_oauth_signup(p_as_owner boolean default false)
 returns user_role
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_provider text;
  v_role public.user_role;
begin
  if v_uid is null then
    raise exception 'Not signed in';
  end if;

  select coalesce(u.raw_app_meta_data->>'provider', 'email') into v_provider
  from auth.users u where u.id = v_uid;
  select p.role into v_role from public.profiles p where p.id = v_uid;

  if v_provider = 'email' or v_role is null then
    return v_role;
  end if;

  update public.profiles set terms_accepted_at = now()
  where id = v_uid and terms_accepted_at is null;

  if p_as_owner and v_role = 'tourist' and public.is_unused_oauth_account(v_uid) then
    perform set_config('ipilgo.oauth_owner_claim', 'on', true);
    update public.profiles set role = 'owner', owner_status = 'pending', tourist_joined_at = null where id = v_uid;
    perform set_config('ipilgo.oauth_owner_claim', 'off', true);
    v_role := 'owner';
  end if;

  return v_role;
end;
$function$;

-- Owner signed in to the tourist app with their existing email + password:
-- registers this account as a tourist too. Admin accounts stay admin-only.
create or replace function public.join_as_tourist(p_username text)
 returns void
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_role public.user_role;
  v_joined timestamptz;
  v_uname text := nullif(trim(p_username), '');
begin
  select role, tourist_joined_at into v_role, v_joined
  from public.profiles where id = (select auth.uid());
  if v_role is null then
    raise exception 'Not signed in';
  end if;
  if v_role = 'admin' then
    raise exception 'Admin accounts can only be used in the admin portal';
  end if;
  if v_joined is not null then
    return;
  end if;
  if v_uname is null or not public.is_valid_username(v_uname) then
    raise exception 'Please choose a valid username';
  end if;

  update public.profiles
    set tourist_joined_at = now(),
        username = coalesce(username, v_uname),
        terms_accepted_at = now()
    where id = (select auth.uid());
end;
$function$;

revoke execute on function public.join_as_tourist(text) from public, anon;
grant execute on function public.join_as_tourist(text) to authenticated;
