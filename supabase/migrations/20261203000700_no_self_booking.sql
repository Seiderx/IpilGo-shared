-- An owner who also uses the tourist app could book their own place.
create or replace function public.prevent_self_booking()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
begin
  if exists (select 1 from public.destinations d where d.id = new.destination_id and d.owner_id = new.tourist_id) then
    raise exception 'This is your own place. You cannot book it.';
  end if;
  return new;
end;
$function$;

create or replace trigger bookings_no_self_booking before insert on public.bookings
  for each row execute function public.prevent_self_booking();
