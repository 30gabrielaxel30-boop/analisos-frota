-- v5.0: valor/hora por funcionário (mão de obra entra no custo). Só quem vê a aba Custos lê e grava.
create table if not exists public.valor_hora (
  tecnico text primary key,
  valor numeric(10,2) not null check (valor >= 0),
  atualizado timestamptz not null default now()
);
alter table public.valor_hora enable row level security;
create policy valor_hora_ver on public.valor_hora for select to authenticated using (public.pode_ver('custos'));
create policy valor_hora_ins on public.valor_hora for insert to authenticated with check (public.pode_ver('custos'));
create policy valor_hora_upd on public.valor_hora for update to authenticated using (public.pode_ver('custos')) with check (public.pode_ver('custos'));
create policy valor_hora_del on public.valor_hora for delete to authenticated using (public.pode_ver('custos'));
