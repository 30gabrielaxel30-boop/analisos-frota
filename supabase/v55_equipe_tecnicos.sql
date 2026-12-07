-- v5.5: cadastro de técnicos (função e setor) para o comparativo da aba Equipe técnica. Só quem vê a aba Equipe lê e grava.
create table if not exists public.equipe_tecnicos (
  tecnico text primary key,
  setor text not null default '',
  funcao text not null default '',
  atualizado timestamptz not null default now()
);
alter table public.equipe_tecnicos enable row level security;
create policy equipe_tec_ver on public.equipe_tecnicos for select to authenticated using (public.pode_ver('equipe'));
create policy equipe_tec_ins on public.equipe_tecnicos for insert to authenticated with check (public.pode_ver('equipe'));
create policy equipe_tec_upd on public.equipe_tecnicos for update to authenticated using (public.pode_ver('equipe')) with check (public.pode_ver('equipe'));
create policy equipe_tec_del on public.equipe_tecnicos for delete to authenticated using (public.pode_ver('equipe'));
