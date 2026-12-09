-- Times fixos com ranking por sequência de dias (aplicado como migration "times_e_ranking").
-- Cada pessoa só enxerga os times em que está; o ranking sai de uma função, nunca das linhas de consumos.

create schema if not exists private;
revoke all on schema private from public;
grant usage on schema private to authenticated;

create table public.times (
  id        uuid primary key default gen_random_uuid(),
  nome      text not null check (char_length(nome) between 2 and 40),
  codigo    text not null unique default upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6)),
  dono      uuid references auth.users(id) on delete set null,  -- sair da conta não derruba o time dos amigos
  criado_em timestamptz not null default now()
);

create table public.membros (
  time_id   uuid not null references public.times(id) on delete cascade,
  user_id   uuid not null default auth.uid() references auth.users(id) on delete cascade,
  entrou_em timestamptz not null default now(),
  primary key (time_id, user_id)
);
create index membros_user on public.membros (user_id);

-- usada pelas policies (fora do schema exposto na API, e sem recursão)
create or replace function private.sou_membro(p_time uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.membros m where m.time_id = p_time and m.user_id = auth.uid())
$$;
revoke execute on function private.sou_membro(uuid) from public, anon;
grant execute on function private.sou_membro(uuid) to authenticated;

alter table public.times enable row level security;
alter table public.membros enable row level security;
revoke all on public.times, public.membros from anon;

create policy "time: ver os meus"        on public.times   for select to authenticated using (private.sou_membro(id));
create policy "membros: ver do meu time" on public.membros for select to authenticated using (private.sou_membro(time_id));
create policy "membros: sair do time"    on public.membros for delete to authenticated using (user_id = auth.uid());
-- criar e entrar só pelas funções abaixo (sem policy de insert)

create or replace function public.criar_time(p_nome text) returns public.times
language plpgsql security definer set search_path = '' as $$
declare t public.times; nome text := btrim(regexp_replace(coalesce(p_nome, ''), '\s+', ' ', 'g'));
begin
  if auth.uid() is null then raise exception 'não autenticado' using errcode = '42501'; end if;
  if char_length(nome) < 2 or char_length(nome) > 40 then raise exception 'nome_invalido' using errcode = '22023'; end if;
  if (select count(*) from public.membros where user_id = auth.uid()) >= 10 then
    raise exception 'limite_de_times' using errcode = '53400';
  end if;
  insert into public.times (nome, dono) values (nome, auth.uid()) returning * into t;
  insert into public.membros (time_id, user_id) values (t.id, auth.uid());
  return t;
end $$;

create or replace function public.entrar_no_time(p_codigo text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare t public.times;
begin
  if auth.uid() is null then raise exception 'não autenticado' using errcode = '42501'; end if;
  select * into t from public.times where codigo = upper(btrim(coalesce(p_codigo, '')));
  if not found then raise exception 'codigo_invalido' using errcode = '22023'; end if;
  if exists (select 1 from public.membros where time_id = t.id and user_id = auth.uid()) then return t.id; end if;
  if (select count(*) from public.membros where user_id = auth.uid()) >= 10 then
    raise exception 'limite_de_times' using errcode = '53400';
  end if;
  if (select count(*) from public.membros where time_id = t.id) >= 30 then
    raise exception 'time_cheio' using errcode = '53400';
  end if;
  insert into public.membros (time_id, user_id) values (t.id, auth.uid());
  return t.id;
end $$;

-- Sequência = dias seguidos com pelo menos 1 lata (p_limite é só um teto técnico, sem regra de zerar).
-- Conta até hoje; se hoje ainda está zerado, vale a sequência que terminou ontem.
create or replace function public.ranking_time(p_time uuid, p_limite int default 1000000)
returns table (user_id uuid, nome text, avatar_url text, sequencia int, melhor int, latas_hoje int, latas_semana int)
language plpgsql stable security definer set search_path = '' as $$
declare hoje date := (now() at time zone 'America/Sao_Paulo')::date;
begin
  if auth.uid() is null or not private.sou_membro(p_time) then
    raise exception 'sem acesso' using errcode = '42501';
  end if;
  return query
  with mt as (select m.user_id as uid from public.membros m where m.time_id = p_time),
  dias as (
    select c.user_id as uid, (c.consumido_em at time zone 'America/Sao_Paulo')::date as dia, count(*)::int as n
    from public.consumos c join mt on mt.uid = c.user_id group by 1, 2),
  validos as (
    select d.uid, d.dia, d.dia - (row_number() over (partition by d.uid order by d.dia))::int as g
    from dias d where d.n between 1 and p_limite),
  ilhas as (select v.uid, count(*)::int as tam, max(v.dia) as fim from validos v group by v.uid, v.g),
  atual as (
    select i.uid, i.tam from ilhas i
    where i.fim >= hoje - 1
      and not exists (select 1 from dias x where x.uid = i.uid and x.dia = hoje and x.n > p_limite)),
  melhor as (select i.uid, max(i.tam) as m from ilhas i group by i.uid)
  select p.id, coalesce(p.nome, 'Sem nome'), p.avatar_url,
         coalesce(a.tam, 0), coalesce(b.m, 0),
         coalesce((select x.n from dias x where x.uid = p.id and x.dia = hoje), 0),
         coalesce((select sum(x.n)::int from dias x where x.uid = p.id and x.dia > hoje - 7), 0)
  from mt join public.profiles p on p.id = mt.uid
  left join atual a on a.uid = p.id
  left join melhor b on b.uid = p.id
  order by 4 desc, 5 desc, 2;
end $$;

revoke execute on function public.criar_time(text), public.entrar_no_time(text), public.ranking_time(uuid, int) from public, anon;
grant execute on function public.criar_time(text), public.entrar_no_time(text), public.ranking_time(uuid, int) to authenticated;
