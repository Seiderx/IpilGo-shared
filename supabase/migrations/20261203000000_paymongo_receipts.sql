-- Payments through IpilGo's PayMongo In-Store QR (replaces each owner's own GCash QR).
-- The tourist pays the QR (exact amount locked in), uploads the GCash receipt, and
-- the verify-receipt edge function checks it with AI and records the payment here.
-- The admin later matches receipts with PayMongo's CSV and pays owners weekly.
-- Additive: the old GCash flow keeps working for app versions already installed.

-- 1. IpilGo's QR (one row). Everyone signed in can read it; only admins change it.
create table if not exists public.payment_settings (
  id boolean primary key default true check (id),
  paymongo_qr text check (paymongo_qr is null or (paymongo_qr like '000201%' and length(paymongo_qr) between 20 and 512)),
  fee_pct numeric(5, 2) not null default 2.00,
  updated_at timestamptz not null default now()
);
insert into public.payment_settings (id) values (true) on conflict (id) do nothing;
alter table public.payment_settings enable row level security;
drop policy if exists "Signed-in users read payment settings" on public.payment_settings;
create policy "Signed-in users read payment settings" on public.payment_settings
  for select to authenticated using (true);
drop policy if exists "Admins update payment settings" on public.payment_settings;
create policy "Admins update payment settings" on public.payment_settings
  for update to authenticated using (public.has_role('admin')) with check (public.has_role('admin'));

-- 2. Every receipt a tourist uploads, with the check result.
--    verified = AI check passed (booking marked paid); rejected = check failed;
--    matched = found in PayMongo's CSV; fake = verified but not in the CSV.
create table if not exists public.payment_receipts (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references public.bookings(id) on delete cascade,
  tourist_id uuid not null references public.profiles(id) on delete cascade,
  amount numeric(10, 2) not null,
  invoice_no text not null check (invoice_no ~ '^[0-9]{6}$'),
  reference_no text,
  receipt_path text not null,
  status text not null check (status in ('verified', 'rejected', 'matched', 'fake')),
  reason text,
  ai_result jsonb,
  created_at timestamptz not null default now(),
  matched_at timestamptz
);
-- One invoice number pays once; failed attempts may be retried with the same number.
create unique index if not exists payment_receipts_invoice_once
  on public.payment_receipts (invoice_no) where status <> 'rejected';
create index if not exists payment_receipts_booking on public.payment_receipts (booking_id);
alter table public.payment_receipts enable row level security;
drop policy if exists "Tourists read own receipts" on public.payment_receipts;
create policy "Tourists read own receipts" on public.payment_receipts
  for select to authenticated using (tourist_id = (select auth.uid()));
drop policy if exists "Owners read receipts of own bookings" on public.payment_receipts;
create policy "Owners read receipts of own bookings" on public.payment_receipts
  for select to authenticated using (exists (
    select 1 from public.bookings b where b.id = booking_id and b.owner_id = (select auth.uid())));
drop policy if exists "Admins manage receipts" on public.payment_receipts;
create policy "Admins manage receipts" on public.payment_receipts
  for all to authenticated using (public.has_role('admin')) with check (public.has_role('admin'));
-- No insert policy for users: only the verify-receipt function (service role) writes.

-- 3. Weekly payouts from IpilGo to owners (price minus the PayMongo fee).
create table if not exists public.owner_payouts (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete cascade,
  gross numeric(10, 2) not null,
  fee numeric(10, 2) not null,
  net numeric(10, 2) not null,
  sent_at timestamptz not null default now(),
  sent_by uuid references public.profiles(id),
  note text
);
alter table public.owner_payouts enable row level security;
drop policy if exists "Owners read own payouts" on public.owner_payouts;
create policy "Owners read own payouts" on public.owner_payouts
  for select to authenticated using (owner_id = (select auth.uid()));
drop policy if exists "Admins manage payouts" on public.owner_payouts;
create policy "Admins manage payouts" on public.owner_payouts
  for all to authenticated using (public.has_role('admin')) with check (public.has_role('admin'));

alter table public.booking_payments
  add column if not exists receipt_id uuid references public.payment_receipts(id),
  add column if not exists payout_id uuid references public.owner_payouts(id);

-- 4. Records a payment whose receipt passed the check. Service role only
--    (called by the verify-receipt edge function, never by the apps).
create or replace function public.record_verified_payment(p_booking_id uuid, p_receipt_id uuid)
 returns void
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  b public.bookings;
  r public.payment_receipts;
  v_paid numeric(10, 2);
begin
  select * into b from public.bookings where id = p_booking_id for update;
  select * into r from public.payment_receipts where id = p_receipt_id;
  if b.id is null or r.id is null or r.booking_id <> b.id or r.status <> 'verified' then
    raise exception 'Receipt does not match this booking';
  end if;
  if b.status <> 'confirmed' or b.amount_paid >= b.deposit_amount then
    raise exception 'This booking has nothing to pay';
  end if;

  v_paid := b.amount_paid + r.amount;
  perform set_config('ipilgo.server_write', 'on', true);
  insert into public.booking_payments (booking_id, kind, amount, method, reference, recorded_by, receipt_id)
  values (b.id,
          case when b.amount_paid = 0 and v_paid >= b.total_amount then 'full' else 'deposit' end,
          r.amount, 'paymongo_qr', r.invoice_no, 'paymongo', r.id);
  -- The tourist pays with GCash; the QR and the money are IpilGo's PayMongo account.
  update public.bookings
     set amount_paid = v_paid,
         payment_method = 'gcash',
         payment_reference = r.invoice_no,
         payment_status = case when v_paid >= total_amount then 'paid'::public.payment_status
                               else 'deposit_paid'::public.payment_status end,
         deposit_paid_at = now(),
         paid_claimed_at = null,
         payment_not_found_at = null
   where id = b.id;
  perform set_config('ipilgo.server_write', 'off', true);
end;
$function$;
revoke all on function public.record_verified_payment(uuid, uuid) from public, anon, authenticated;
grant execute on function public.record_verified_payment(uuid, uuid) to service_role;

-- 5. Private bucket for receipt screenshots: tourists upload into their own folder.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('payment-receipts', 'payment-receipts', false, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;
drop policy if exists "Tourists upload own receipts" on storage.objects;
create policy "Tourists upload own receipts" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'payment-receipts' and (storage.foldername(name))[1] = (select auth.uid())::text);
drop policy if exists "Tourists read own receipts" on storage.objects;
create policy "Tourists read own receipts" on storage.objects
  for select to authenticated
  using (bucket_id = 'payment-receipts'
         and ((storage.foldername(name))[1] = (select auth.uid())::text or public.has_role('admin')));

-- 6. Owners no longer need their own GCash QR to accept a booking with a down
--    payment once IpilGo's QR is set (only that condition changes).
create or replace function public.protect_booking_payment_fields()
 returns trigger
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  jwt_role text := coalesce(auth.jwt() ->> 'role', '');
  is_owner boolean := auth.uid() = old.owner_id;
  is_admin boolean := auth.uid() is not null and has_role('admin'::user_role);
  manila_today date := (now() at time zone 'Asia/Manila')::date;
begin
  if jwt_role = 'service_role' or auth.uid() is null
     or current_setting('ipilgo.server_write', true) = 'on' then
    return new;
  end if;

  if new.payment_status is distinct from old.payment_status
     or new.payment_reference is distinct from old.payment_reference
     or new.payment_method is distinct from old.payment_method
     or new.total_amount is distinct from old.total_amount
     or new.deposit_amount is distinct from old.deposit_amount
     or new.amount_due_now is distinct from old.amount_due_now
     or new.amount_paid is distinct from old.amount_paid
     or new.payment_choice is distinct from old.payment_choice
     or new.deposit_refundable is distinct from old.deposit_refundable
     or new.refund_due is distinct from old.refund_due
     or new.refund_amount is distinct from old.refund_amount
     or new.refunded_at is distinct from old.refunded_at
     or new.respond_by is distinct from old.respond_by
     or new.confirmed_at is distinct from old.confirmed_at
     or new.pay_by is distinct from old.pay_by
     or new.deposit_paid_at is distinct from old.deposit_paid_at
     or new.free_cancel_until is distinct from old.free_cancel_until
     or new.paid_claimed_at is distinct from old.paid_claimed_at
     or new.refund_by is distinct from old.refund_by then
    raise exception 'Payment fields can only be updated by verified server-side payment processing';
  end if;

  if is_admin then
    if (to_jsonb(new) - array['status', 'cancel_reason'])
       is distinct from (to_jsonb(old) - array['status', 'cancel_reason']) then
      raise exception 'Admins can only decline or cancel a booking';
    end if;
    if new.status is not distinct from old.status then
      return new;
    end if;
    if not ((old.status = 'pending' and new.status = 'rejected')
            or (old.status in ('pending', 'confirmed') and new.status = 'cancelled')) then
      raise exception 'Admins can decline a pending booking or cancel an active one. Accepting and completing are the owner''s call.';
    end if;
    if nullif(trim(coalesce(new.cancel_reason, '')), '') is null then
      raise exception 'Give the tourist a reason';
    end if;
    return new;
  end if;

  if new.status is not distinct from old.status then
    return new;
  end if;

  if is_owner then
    if old.status = 'pending' and new.status = 'confirmed' then
      if old.deposit_amount > 0
         and not exists (select 1 from payment_settings where paymongo_qr is not null)
         and not exists (select 1 from profiles where id = old.owner_id and gcash_qr is not null) then
        raise exception 'Add your GCash QR in Profile > Payments first, so the tourist can pay the down payment';
      end if;
    elsif old.status = 'pending' and new.status = 'rejected' then
      if nullif(trim(coalesce(new.cancel_reason, '')), '') is null then
        new.cancel_reason := 'The owner could not take this booking';
      end if;
    elsif old.status = 'confirmed' and new.status = 'cancelled' then
      if old.paid_claimed_at is not null then
        raise exception 'The tourist says they paid. Check your GCash and tap Received or Not received first';
      end if;
      if nullif(trim(coalesce(new.cancel_reason, '')), '') is null then
        raise exception 'Tell the tourist why you are cancelling';
      end if;
    elsif old.status = 'confirmed' and new.status = 'completed' then
      if old.booking_date > manila_today then
        raise exception 'A booking can only be marked completed on or after its date';
      end if;
      if old.deposit_amount > 0 and old.amount_paid < old.deposit_amount then
        raise exception 'The down payment for this booking is not paid yet';
      end if;
    else
      raise exception 'Owners can confirm or decline requests, cancel confirmed bookings, or mark them completed';
    end if;
  elsif auth.uid() = old.tourist_id then
    if new.status <> 'cancelled' then
      raise exception 'Tourists can only cancel their bookings';
    end if;
    if old.paid_claimed_at is not null then
      raise exception 'The owner is checking your payment. Wait for their answer before cancelling';
    end if;
  end if;

  return new;
end;
$function$;
