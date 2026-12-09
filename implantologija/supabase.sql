-- MIT Medical Group · Имплантологија — база во Supabase
-- Залепете го целото во Supabase → SQL Editor → New query → Run.
-- Правила: секој што го отвора линкот (доктор, без најава) може САМО да внесе нов запис.
--          Не може да чита, менува ни брише. Само администраторот (најавен) гледа и менува сè.

create table if not exists public.records (
  id         text primary key,
  data       jsonb not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.settings (
  id   int primary key default 1 check (id = 1),
  data jsonb not null default '{}'::jsonb
);

create table if not exists public.admins (
  user_id uuid primary key references auth.users(id) on delete cascade
);

alter table public.records  enable row level security;
alter table public.settings enable row level security;
alter table public.admins   enable row level security;   -- без правила: никој не ја чита преку интернет

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public
as $$ select exists (select 1 from public.admins where user_id = auth.uid()) $$;
revoke all on function public.is_admin() from public;
grant execute on function public.is_admin() to anon, authenticated;

drop policy if exists "doctors insert new"   on public.records;
drop policy if exists "admin read records"   on public.records;
drop policy if exists "admin update records" on public.records;
drop policy if exists "admin delete records" on public.records;
drop policy if exists "admin settings"       on public.settings;

-- Внес на нов запис (доктор без најава или администратор); ограничување на големината против злоупотреба
create policy "doctors insert new" on public.records
  for insert to anon, authenticated
  with check (octet_length(data::text) < 300000);

create policy "admin read records" on public.records
  for select to authenticated using (public.is_admin());
create policy "admin update records" on public.records
  for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy "admin delete records" on public.records
  for delete to authenticated using (public.is_admin());

create policy "admin settings" on public.settings
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

revoke all on public.records, public.settings, public.admins from anon, authenticated;
grant insert on public.records to anon;
grant select, insert, update, delete on public.records  to authenticated;
grant select, insert, update, delete on public.settings to authenticated;

-- ПОТОА (откако ќе го креирате администраторот во Authentication → Users):
-- insert into public.admins (user_id)
--   select id from auth.users where email = 'bozjidar@mit-implant.local';

-- Јавно само заглавјето на клиниката (име, поднаслов, адреса, бои) за прегледот кај докторите.
-- Табелата settings останува заклучена; примачите на е-пошта и останатото не се гледаат.
create or replace function public.public_branding() returns jsonb
language sql stable security definer set search_path = public
as $$
  select coalesce((select jsonb_strip_nulls(jsonb_build_object(
    'clinic', data->'clinic', 'sub', data->'sub', 'address', data->'address',
    'brand', data->'brand', 'accent', data->'accent'))
    from public.settings where id = 1), '{}'::jsonb)
$$;
revoke all on function public.public_branding() from public;
grant execute on function public.public_branding() to anon, authenticated;
