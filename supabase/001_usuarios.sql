-- Monstrômetro: usuários e consumo por usuário.
-- Rodar uma vez no SQL Editor do Supabase (ou via migration).

-- Perfil público de cada usuário (criado automático no primeiro login)
create table if not exists public.profiles (
  id         uuid primary key references auth.users(id) on delete cascade,
  nome       text,
  avatar_url text,
  criado_em  timestamptz not null default now()
);

-- Uma linha por lata tomada
create table if not exists public.consumos (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null default auth.uid() references auth.users(id) on delete cascade,
  consumido_em timestamptz not null default now(),
  sabor        text not null default 'Original',
  preco        numeric check (preco >= 0),
  mg           integer check (mg > 0)
);
create index if not exists consumos_user_data on public.consumos (user_id, consumido_em desc);

-- Cada um só enxerga e mexe no que é seu
alter table public.profiles enable row level security;
alter table public.consumos enable row level security;

create policy "perfil: ler o próprio"   on public.profiles for select using (id = auth.uid());
create policy "perfil: editar o próprio" on public.profiles for update using (id = auth.uid()) with check (id = auth.uid());

create policy "consumo: ler os próprios"    on public.consumos for select using (user_id = auth.uid());
create policy "consumo: inserir os próprios" on public.consumos for insert with check (user_id = auth.uid());
create policy "consumo: editar os próprios"  on public.consumos for update using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "consumo: apagar os próprios"  on public.consumos for delete using (user_id = auth.uid());

-- Cria o perfil quando alguém entra pela primeira vez com o Google
create or replace function public.novo_usuario() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, nome, avatar_url)
  values (new.id,
          coalesce(new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'name'),
          new.raw_user_meta_data->>'avatar_url')
  on conflict (id) do nothing;
  return new;
end $$;

drop trigger if exists ao_criar_usuario on auth.users;
create trigger ao_criar_usuario after insert on auth.users
  for each row execute function public.novo_usuario();

-- Só o trigger precisa chamar a função; fecha o acesso via API
revoke execute on function public.novo_usuario() from public, anon, authenticated;

-- Cadastro básico e sincronização (aplicado como migration "cadastro_e_sync")
alter table public.profiles
  add column if not exists estado text check (estado ~ '^[A-Z]{2}$'),
  add column if not exists cidade text check (char_length(cidade) between 2 and 80);
alter table public.profiles add constraint profiles_nome_len check (nome is null or char_length(nome) <= 80);
alter table public.consumos add column if not exists lata text;
alter table public.consumos add constraint consumos_user_momento unique (user_id, consumido_em);

-- Promoções por região (migration "promos_por_regiao_e_leitura_logados")
alter policy "leitura publica" on public.promos to anon, authenticated;
create or replace view public.promos_app with (security_invoker = true) as
  select loja, nome, sabor, volume_ml, qtd_latas, preco,
         round(preco / qtd_latas::numeric, 2) as preco_por_lata,
         online, url, atualizado_em, regiao
  from public.promos
  where disponivel
  order by round(preco / qtd_latas::numeric, 2), atualizado_em desc;
