-- MIT Medical Group · Стоматологија — база во Supabase (истиот проект како Имплантологија)
-- Залепете го целото во Supabase → SQL Editor → New query → Run. Може да се пушти повеќе пати (идемпотентно).
-- Претпоставка: implantologija/supabase.sql е веќе пуштен (табелите settings и admins и функциите
-- is_admin(), public_branding() и my_doctor() постојат). Табелите на имплантологија не се менуваат.
--
-- Правила: најавен доктор / сестра може САМО да внесе нова посета (не чита, не менува, не брише).
--          Само администраторот гледа, менува и брише. Без најава нема пристап.
--          Секоја посета автоматски памети кој ја внел (created_by, created_email).

do $$ begin
  if to_regclass('public.settings') is null or to_regclass('public.admins') is null
     or to_regprocedure('public.is_admin()') is null then
    raise exception 'Прво пуштете го implantologija/supabase.sql (табелите settings, admins и функцијата is_admin).';
  end if;
end $$;

-- 1. Посети во општа стоматологија (ист облик како records)
create table if not exists public.dent_records (
  id            text primary key,
  data          jsonb not null,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  created_by    uuid default auth.uid(),
  created_email text default (auth.jwt() ->> 'email')
);
alter table public.dent_records add column if not exists created_by    uuid default auth.uid();
alter table public.dent_records add column if not exists created_email text default (auth.jwt() ->> 'email');
create index if not exists dent_records_created_at_idx on public.dent_records (created_at desc);

alter table public.dent_records enable row level security;

drop policy if exists "dent insert new"   on public.dent_records;
drop policy if exists "dent admin read"   on public.dent_records;
drop policy if exists "dent admin update" on public.dent_records;
drop policy if exists "dent admin delete" on public.dent_records;

-- Внес на нова посета само со најава; кој ја внел се пишува автоматски и не може да се фалсификува
create policy "dent insert new" on public.dent_records
  for insert to authenticated
  with check (octet_length(data::text) < 300000
              and created_by = auth.uid()
              and created_email is not distinct from (auth.jwt() ->> 'email'));

create policy "dent admin read" on public.dent_records
  for select to authenticated using (public.is_admin());
create policy "dent admin update" on public.dent_records
  for update to authenticated using (public.is_admin())
  with check (public.is_admin() and octet_length(data::text) < 300000);
create policy "dent admin delete" on public.dent_records
  for delete to authenticated using (public.is_admin());

revoke all on public.dent_records from anon, authenticated;
grant select, insert, update, delete on public.dent_records to authenticated;

-- 2. Податоци што им требаат на најавените доктори и сестри за формата:
--    каталогот на материјали (Поставки → клуч dent), поднасловот и листата на лекари
--    (само име и улога од Поставки → Најави на доктори, без кориснички имиња).
--    Табелата settings останува заклучена; примачите на е-пошта и останатото не се гледаат.
create or replace function public.dent_public() returns jsonb
language sql stable security definer set search_path = public
as $$
  select coalesce((
    select jsonb_strip_nulls(jsonb_build_object(
      'catalog', s.data -> 'dent' -> 'catalog',
      'sub',     s.data -> 'dent' -> 'sub',
      'staff',  (select coalesce(jsonb_agg(jsonb_build_object('name', l ->> 'name', 'role', l ->> 'role')), '[]'::jsonb)
                   from jsonb_array_elements(case when jsonb_typeof(s.data -> 'logins') = 'array'
                                                  then s.data -> 'logins' else '[]'::jsonb end) l
                  where coalesce(l ->> 'name', '') <> '')))
    from public.settings s where s.id = 1), '{}'::jsonb)
$$;
revoke all on function public.dent_public() from public, anon;
grant execute on function public.dent_public() to authenticated;
