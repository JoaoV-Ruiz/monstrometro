-- Endurecimento (dez/2026): limites nos campos livres e nada de consumo no futuro.
alter table public.consumos
  add constraint consumos_sabor_len check (char_length(sabor) between 1 and 40),
  add constraint consumos_lata_len check (lata is null or char_length(lata) <= 40),
  add constraint consumos_mg_max check (mg is null or mg <= 2000),
  add constraint consumos_preco_max check (preco is null or preco <= 1000);

alter table public.profiles
  add constraint profiles_avatar_https check (avatar_url is null or (avatar_url ~ '^https://' and char_length(avatar_url) <= 500));

create or replace function private.consumo_sem_futuro() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.consumido_em > now() + interval '10 minutes' then
    raise exception 'consumo_no_futuro' using errcode = '22023';
  end if;
  return new;
end $$;
drop trigger if exists consumo_sem_futuro on public.consumos;
create trigger consumo_sem_futuro before insert or update on public.consumos
  for each row execute function private.consumo_sem_futuro();
revoke all on function private.consumo_sem_futuro() from public, anon, authenticated;
