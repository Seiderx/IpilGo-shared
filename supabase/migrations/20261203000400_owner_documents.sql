-- Owner sign-up with papers (advisor): owner sends a valid ID photo and their first spot
-- with its business permit photo; the admin approves owner + spot in one review.
-- Photos sit in a private bucket only the owner and admins can read.

alter table public.profiles add column if not exists valid_id_path text;
alter table public.destinations add column if not exists permit_path text;

insert into storage.buckets (id, name, public)
values ('owner-documents', 'owner-documents', false)
on conflict (id) do nothing;

create policy "Owners upload own documents" on storage.objects for insert to authenticated
  with check (bucket_id = 'owner-documents' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "Owners and admins read owner documents" on storage.objects for select to authenticated
  using (bucket_id = 'owner-documents'
         and ((storage.foldername(name))[1] = (select auth.uid())::text or public.has_role('admin')));

-- Owners waiting for approval may set up their first spot (it stays pending until approved).
create or replace function public.is_owner_applicant_or_approved()
 returns boolean
 language sql
 stable security definer
 set search_path to ''
as $function$
  select exists (
    select 1 from public.profiles
    where id = (select auth.uid()) and role = 'owner' and owner_status in ('approved', 'pending')
  );
$function$;

alter policy "Owners can insert own destinations" on public.destinations
  with check (owner_id = (select auth.uid()) and public.is_owner_applicant_or_approved());
alter policy "Owners can update own destinations" on public.destinations
  using (owner_id = (select auth.uid()) and public.is_owner_applicant_or_approved());
alter policy "Owners upload destination images to own folder" on storage.objects
  with check (bucket_id = 'destination-images'
              and (storage.foldername(name))[1] = (select auth.uid())::text
              and public.is_owner_applicant_or_approved());

-- Server rules: no owner approval without an ID, no first approval of an owner's spot without a permit.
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
  elsif new.status = 'approved' and old.status is distinct from 'approved'
        and new.owner_id is not null and new.approved_snapshot is null and new.permit_path is null then
    raise exception 'This spot has no business permit yet.';
  end if;
  return new;
end;
$function$;

create trigger profiles_require_owner_papers before update of owner_status on public.profiles
  for each row execute function public.require_owner_papers();
-- Named "a_" so it runs before zz_destination_approved_snapshot fills the snapshot.
create trigger destinations_a_require_permit before update of status on public.destinations
  for each row execute function public.require_owner_papers();
