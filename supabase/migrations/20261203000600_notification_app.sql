-- Which app a notification belongs to. One email can be both a tourist and an owner,
-- and each app showed (and pushed) the other app's messages, e.g. "New booking request"
-- in the tourist app. null = both apps (town news, tests).

alter table public.notifications add column if not exists app text
  check (app in ('tourist', 'owner'));

create or replace function public.notification_app(p_user uuid, p_booking uuid, p_type text, p_title text)
 returns text
 language sql
 stable security definer
 set search_path to ''
as $function$
  select coalesce(
    -- A booking tells it best: the spot owner's copy or the tourist's copy.
    (select case when b.owner_id = p_user then 'owner' when b.tourist_id = p_user then 'tourist' end
       from public.bookings b where b.id = p_booking),
    case
      when p_type in ('booking_request', 'destination_status', 'owner_status', 'review') then 'owner'
      when p_type = 'recommendation' then 'tourist'
      when p_title in ('Booking cancelled by the tourist', 'Check your GCash') then 'owner'
      when p_type in ('booking_status', 'payment') then
        -- Booking gone: "Payment received" goes to both sides, so fall back on the role.
        case when p_title in ('Booking confirmed', 'Booking cancelled', 'Booking declined', 'Trip completed',
                              'Refund sent', 'Payment not received', 'Cash payment recorded') then 'tourist'
             when (select role from public.profiles where id = p_user) = 'owner' then 'owner'
             else 'tourist' end
    end);
$function$;

create or replace function public.set_notification_app()
 returns trigger
 language plpgsql
 set search_path to ''
as $function$
begin
  if new.app is null then
    new.app := public.notification_app(new.user_id, new.booking_id, new.type, new.title);
  end if;
  return new;
end;
$function$;

create or replace trigger notifications_set_app before insert on public.notifications
  for each row execute function public.set_notification_app();

update public.notifications set app = public.notification_app(user_id, booking_id, type, title) where app is null and type <> 'general';

-- Push only to the phones of the app the message is for.
create or replace function public.forward_notification_to_push()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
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
      'booking_id', new.booking_id,
      'app', new.app
    )
  );
  return null;
exception when others then
  return null;
end;
$function$;
