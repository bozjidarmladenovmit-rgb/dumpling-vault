-- MIT Medical Group · Стоматологија — база во Supabase
-- Залепете го целото во Supabase → SQL Editor → New query → Run. Може да се пушти повеќе пати.
-- Целосно одделено од имплантологија: свои табели (dent_records, dent_settings) и свои функции (dent_*).
-- Табелите и функциите на имплантологија НЕ се менуваат. Од нив само се чита is_admin()
-- (истиот администратор) и се користат истите корисничи сметки за најава.
-- Правила: најавен корисник (доктор / сестра) може САМО да внесе нова посета.
--          Не може да чита, менува ни брише. Само администраторот гледа и менува сè.

create table if not exists public.dent_records (
  id            text primary key,
  data          jsonb not null,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  created_by    uuid default auth.uid(),
  created_email text default (auth.jwt() ->> 'email')
);

create table if not exists public.dent_settings (
  id   int primary key default 1 check (id = 1),
  data jsonb not null default '{}'::jsonb
);

alter table public.dent_records  enable row level security;
alter table public.dent_settings enable row level security;

drop policy if exists "dent insert new"   on public.dent_records;
drop policy if exists "dent admin read"   on public.dent_records;
drop policy if exists "dent admin update" on public.dent_records;
drop policy if exists "dent admin delete" on public.dent_records;
drop policy if exists "dent admin settings" on public.dent_settings;

-- Внес само со најава; кој ја внел посетата се пишува автоматски и не може да се фалсификува
create policy "dent insert new" on public.dent_records
  for insert to authenticated
  with check (octet_length(data::text) < 400000
              and created_by = auth.uid()
              and created_email is not distinct from (auth.jwt() ->> 'email'));

create policy "dent admin read" on public.dent_records
  for select to authenticated using (public.is_admin());
create policy "dent admin update" on public.dent_records
  for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy "dent admin delete" on public.dent_records
  for delete to authenticated using (public.is_admin());

create policy "dent admin settings" on public.dent_settings
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

revoke all on public.dent_records, public.dent_settings from anon, authenticated;
grant select, insert, update, delete on public.dent_records  to authenticated;
grant select, insert, update, delete on public.dent_settings to authenticated;

-- Заглавје на клиниката за докторите (само име, поднаслов, адреса, бои)
create or replace function public.dent_branding() returns jsonb
language sql stable security definer set search_path = public
as $$
  select coalesce((select jsonb_strip_nulls(jsonb_build_object(
    'clinic', data->'clinic', 'sub', data->'sub', 'address', data->'address',
    'brand', data->'brand', 'accent', data->'accent'))
    from public.dent_settings where id = 1), '{}'::jsonb)
$$;
revoke all on function public.dent_branding() from public;
grant execute on function public.dent_branding() to anon, authenticated;

-- Профил на најавениот (име и улога од Поставки → Најави на доктори во оваа апликација).
-- Секој го добива само својот ред; останатите поставки остануваат заклучени.
create or replace function public.dent_my_doctor() returns jsonb
language sql stable security definer set search_path = public
as $$
  select coalesce((
    select l from public.dent_settings s,
      jsonb_array_elements(case when jsonb_typeof(s.data->'logins') = 'array' then s.data->'logins' else '[]'::jsonb end) l
    where s.id = 1 and lower(l->>'u') = lower(split_part(auth.jwt() ->> 'email', '@', 1))
    limit 1), '{}'::jsonb)
$$;
revoke all on function public.dent_my_doctor() from public, anon;
grant execute on function public.dent_my_doctor() to authenticated;
