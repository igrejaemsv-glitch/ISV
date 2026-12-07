-- Escala da Igreja: banco de dados no Supabase.
-- Cole tudo no SQL Editor (menu esquerdo) e clique em Run. Pode rodar de novo sem problema.

create table if not exists public.membros (
  id uuid primary key default gen_random_uuid(),
  nome text not null,
  funcoes text not null default '',
  email text,
  whatsapp text not null default '',
  papel text not null default 'membro' check (papel in ('membro','lider'))
);
create unique index if not exists membros_email_unico on public.membros (lower(email)) where email is not null;

create table if not exists public.musicas (
  id uuid primary key default gen_random_uuid(),
  titulo text not null,
  artista text not null default '',
  tom text not null default '',
  link text not null default '',
  video text not null default '',
  cifra text not null default '',
  letra text not null default '',
  hid text not null default ''
);

create table if not exists public.eventos (
  id uuid primary key default gen_random_uuid(),
  nome text not null,
  data date not null,
  hora text not null default '19:30',
  escala jsonb not null default '[]',
  repertorio jsonb not null default '[]',
  presenca jsonb
);

-- Arquivo .mufl original do Holyrics (modelo usado na exportação)
create table if not exists public.holyrics_modelo (
  id int primary key default 1 check (id = 1),
  b64 text not null
);

-- Quem está logado e quem é líder (pelo e-mail da conta)
create or replace function public.meu_email() returns text
language sql stable as $$ select lower(coalesce(auth.jwt() ->> 'email', '')) $$;

create or replace function public.eh_membro() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from membros where email is not null and lower(email) = public.meu_email())
$$;

create or replace function public.eh_lider() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from membros where papel = 'lider' and email is not null and lower(email) = public.meu_email())
$$;

-- Permissões por linha: membros leem; só líderes criam, editam e excluem
alter table public.membros enable row level security;
alter table public.musicas enable row level security;
alter table public.eventos enable row level security;
alter table public.holyrics_modelo enable row level security;

drop policy if exists membros_lider on public.membros;
create policy membros_lider on public.membros for all to authenticated using (public.eh_lider()) with check (public.eh_lider());

drop policy if exists musicas_ler on public.musicas;
create policy musicas_ler on public.musicas for select to authenticated using (public.eh_membro());
drop policy if exists musicas_lider on public.musicas;
create policy musicas_lider on public.musicas for all to authenticated using (public.eh_lider()) with check (public.eh_lider());

drop policy if exists eventos_ler on public.eventos;
create policy eventos_ler on public.eventos for select to authenticated using (public.eh_membro());
drop policy if exists eventos_lider on public.eventos;
create policy eventos_lider on public.eventos for all to authenticated using (public.eh_lider()) with check (public.eh_lider());

drop policy if exists modelo_lider on public.holyrics_modelo;
create policy modelo_lider on public.holyrics_modelo for all to authenticated using (public.eh_lider()) with check (public.eh_lider());

grant select, insert, update, delete on public.membros, public.musicas, public.eventos, public.holyrics_modelo to authenticated;

-- Lista da equipe: contatos (e-mail, WhatsApp, papel) só aparecem para líderes e para a própria pessoa
create or replace function public.membros_visiveis()
returns table (id uuid, nome text, funcoes text, email text, whatsapp text, papel text, sou_eu boolean)
language sql stable security definer set search_path = public as $$
  select m.id, m.nome, m.funcoes,
         case when public.eh_lider() or lower(m.email) = public.meu_email() then m.email end,
         case when public.eh_lider() or lower(m.email) = public.meu_email() then m.whatsapp end,
         case when public.eh_lider() or lower(m.email) = public.meu_email() then m.papel end,
         coalesce(lower(m.email) = public.meu_email(), false)
  from public.membros m
  where public.eh_membro()
$$;

-- Cada pessoa só responde (confirma ou recusa) a própria escala
create or replace function public.responder(p_evento uuid, p_idx int, p_status text) returns void
language plpgsql security definer set search_path = public as $$
declare m_id uuid; esc jsonb;
begin
  if p_status not in ('confirmado', 'recusado') then raise exception 'Resposta inválida'; end if;
  select id into m_id from membros where email is not null and lower(email) = public.meu_email();
  if m_id is null then raise exception 'Você não está na equipe.'; end if;
  select escala into esc from eventos where id = p_evento for update;
  if esc is null or p_idx < 0 or p_idx >= jsonb_array_length(esc) or (esc -> p_idx ->> 'membroId') is distinct from m_id::text then
    raise exception 'Você não está nesta escala.';
  end if;
  update eventos set escala = jsonb_set(esc, array[p_idx::text, 'status'], to_jsonb(p_status)) where id = p_evento;
end $$;

-- Usada na tela de login: só pede o código se o e-mail está cadastrado na equipe
create or replace function public.email_cadastrado(p_email text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from membros where email is not null and lower(email) = lower(trim(p_email)))
$$;

grant execute on function public.membros_visiveis() to authenticated;
grant execute on function public.responder(uuid, int, text) to authenticated;
grant execute on function public.email_cadastrado(text) to anon, authenticated;

-- PRIMEIRO LÍDER: troque o nome e o e-mail abaixo e rode esta linha uma vez.
-- insert into public.membros (nome, email, papel) values ('Seu Nome', 'seu@email.com', 'lider');
