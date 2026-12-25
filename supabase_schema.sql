-- FAREL STORE Supabase Schema (v4)
create extension if not exists pgcrypto;

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  ref_code text unique not null,
  buyer_name text not null,
  proxy_username text not null,
  package_label text not null,
  payment_method text not null,
  price_note text not null,
  proof_path text not null,
  status text not null default 'pending' check (status in ('pending', 'confirmed', 'rejected')),
  admin_note text default '',
  created_at timestamptz not null default now(),
  confirmed_at timestamptz
);

create index if not exists orders_ref_code_idx on public.orders (ref_code);
create index if not exists orders_status_created_idx on public.orders (status, created_at desc);

alter table public.orders enable row level security;

-- Buyer bisa insert order baru (validasi lanjutan bisa lewat Edge Function/RPC)
create policy "public_insert_orders"
on public.orders
for insert
to anon, authenticated
with check (status = 'pending');

-- Admin terautentikasi bisa baca & update semua order
create policy "admin_select_orders"
on public.orders
for select
to authenticated
using (true);

create policy "admin_update_orders"
on public.orders
for update
to authenticated
using (true)
with check (true);

-- Fungsi aman untuk buyer cek status order berdasar ref_code + proxy_username (tanpa expose semua baris)
create or replace function public.check_order_status(p_ref_code text, p_proxy_username text)
returns table (
  ref_code text,
  package_label text,
  payment_method text,
  status text,
  admin_note text,
  created_at timestamptz,
  confirmed_at timestamptz
)
language sql
security definer
set search_path = public
as $$
  select
    o.ref_code,
    o.package_label,
    o.payment_method,
    o.status,
    o.admin_note,
    o.created_at,
    o.confirmed_at
  from public.orders o
  where upper(trim(o.ref_code)) = upper(trim(p_ref_code))
    and lower(trim(o.proxy_username)) = lower(trim(p_proxy_username))
  limit 1;
$$;

grant execute on function public.check_order_status(text, text) to anon, authenticated;

-- Bucket Storage untuk bukti pembayaran (buat bucket 'payment-proofs' di Dashboard atau via SQL)
insert into storage.buckets (id, name, public)
values ('payment-proofs', 'payment-proofs', false)
on conflict (id) do nothing;

create policy "public_upload_proofs"
on storage.objects
for insert
to anon, authenticated
with check (bucket_id = 'payment-proofs');

create policy "admin_read_proofs"
on storage.objects
for select
to authenticated
using (bucket_id = 'payment-proofs');
