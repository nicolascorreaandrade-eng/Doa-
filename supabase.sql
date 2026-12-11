-- Rode este arquivo inteiro no Supabase: SQL Editor > New query > Run
create extension if not exists unaccent with schema extensions;

-- PERFIS (dados extras do usuário; e-mail e senha ficam no login do Supabase)
create table public.perfis (
  id uuid primary key references auth.users(id) on delete cascade,
  nome text not null,
  numero text not null,
  estado text not null check (estado in ('AC','AL','AP','AM','BA','CE','DF','ES','GO','MA','MT','MS','MG','PA','PB','PR','PE','PI','RJ','RN','RS','RO','RR','SC','SP','SE','TO'))
);

create function public.novo_usuario() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into perfis (id, nome, numero, estado)
  values (new.id,
          coalesce(new.raw_user_meta_data->>'nome', ''),
          coalesce(new.raw_user_meta_data->>'numero', ''),
          upper(coalesce(new.raw_user_meta_data->>'estado', '')));
  return new;
end $$;

create trigger ao_criar_usuario after insert on auth.users
for each row execute function public.novo_usuario();

-- DOAÇÕES
create table public.doacoes (
  id bigint generated always as identity primary key,
  usuario_id uuid not null references auth.users(id) on delete cascade,
  nome text not null,
  nome_busca text not null,
  descricao text,
  categoria text not null,
  endereco text not null,
  foto text,
  estado text not null,
  doador_nome text not null,
  doador_numero text not null,
  doado boolean not null default false,
  criado_em timestamptz not null default now()
);
create index on public.doacoes (estado, doado, nome_busca text_pattern_ops);

-- Estado do usuário logado
create function public.meu_estado() returns text
language sql stable security definer set search_path = public as $$
  select estado from perfis where id = auth.uid()
$$;

-- Preenche os campos sensíveis no servidor (o usuário não consegue burlar)
create function public.preparar_doacao() returns trigger
language plpgsql security definer set search_path = public, extensions as $$
declare p perfis;
begin
  if tg_op = 'INSERT' then
    select * into p from perfis where id = auth.uid();
    new.usuario_id := auth.uid();
    new.estado := p.estado;
    new.doador_nome := p.nome;
    new.doador_numero := p.numero;
    new.doado := false;
    new.nome_busca := lower(unaccent(new.nome));
  else -- só "doado" pode mudar
    new.usuario_id := old.usuario_id;
    new.nome := old.nome;
    new.nome_busca := old.nome_busca;
    new.descricao := old.descricao;
    new.categoria := old.categoria;
    new.endereco := old.endereco;
    new.foto := old.foto;
    new.estado := old.estado;
    new.doador_nome := old.doador_nome;
    new.doador_numero := old.doador_numero;
  end if;
  return new;
end $$;

create trigger preparar before insert or update on public.doacoes
for each row execute function public.preparar_doacao();

-- REGRAS DE ACESSO
alter table public.perfis enable row level security;
alter table public.doacoes enable row level security;

create policy "ver proprio perfil" on public.perfis
  for select to authenticated using (id = auth.uid());

-- Vê: as próprias doações + doações não doadas do próprio estado
create policy "ver doacoes" on public.doacoes
  for select to authenticated
  using (usuario_id = auth.uid() or (doado = false and estado = public.meu_estado()));

create policy "publicar" on public.doacoes
  for insert to authenticated with check (usuario_id = auth.uid());

create policy "marcar doado" on public.doacoes
  for update to authenticated using (usuario_id = auth.uid()) with check (usuario_id = auth.uid());
