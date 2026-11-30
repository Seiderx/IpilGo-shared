-- Users can clear (delete) their own notifications from the app.
create policy "Users delete own notifications" on public.notifications
  for delete to authenticated
  using ((select auth.uid()) = user_id);
