-- Which part of a town event poster shows on the tourist Home banner:
-- vertical position of the crop, 0 = top, 100 = bottom. Null = app default.
-- The event page always shows the whole poster.
alter table public.events
  add column if not exists home_focus_y smallint
  check (home_focus_y between 0 and 100);
