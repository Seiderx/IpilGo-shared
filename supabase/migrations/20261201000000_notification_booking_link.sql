-- Booking notifications remember their booking, and the phone push carries it,
-- so a tap opens that booking's form (tourist: pay; owner: confirm / received).

alter table public.notifications
  add column if not exists booking_id uuid references public.bookings(id) on delete set null;

create or replace function public.notify(p_user uuid, p_title text, p_body text, p_type text, p_booking uuid)
returns void
language sql
security definer
set search_path to ''
as $$
  insert into public.notifications (user_id, title, body, type, read, booking_id)
  select p_user, p_title, p_body, p_type, false, p_booking
  where p_user is not null;
$$;
revoke all on function public.notify(uuid, text, text, text, uuid) from public, anon, authenticated;

-- Every notify(...) call in the booking trigger passes the booking it is about.
do $$
declare
  def text := pg_get_functiondef('public.notify_booking_changes'::regproc);
begin
  def := replace(def, '''booking_request'');', '''booking_request'', new.id);');
  def := replace(def, '''booking_status'');', '''booking_status'', new.id);');
  def := replace(def, '''payment'');', '''payment'', new.id);');
  execute def;
end $$;

create or replace function public.forward_notification_to_push()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
begin
  perform net.http_post(
    url := 'https://dbkqemjfxtksjxrwrclf.supabase.co/functions/v1/send-push',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-push-secret', public.push_webhook_secret()
    ),
    body := jsonb_build_object(
      'user_id', new.user_id,
      'title', new.title,
      'body', new.body,
      'type', new.type,
      'booking_id', new.booking_id
    )
  );
  return null;
exception when others then
  return null;
end;
$$;
