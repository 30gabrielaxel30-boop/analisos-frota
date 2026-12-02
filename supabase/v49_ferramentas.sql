-- v4.9: controle de ferramentas da oficina (catálogo, cautela, entrega e devolução)
create table if not exists public.ferramentas (
  cod text primary key,
  descricao text not null,
  categoria text not null,
  marca text,
  qtd integer not null default 1 check (qtd >= 1),
  estado text not null default 'Bom' check (estado in ('Bom','Desgastado','Com defeito')),
  controle text not null default 'Almoxarifado' check (controle in ('Almoxarifado','Cautela')),
  localizacao text,
  status text not null default 'Disponível' check (status in ('Disponível','Em uso','Sob cautela','Em reparo','Baixada','Perdida')),
  criado_em timestamptz not null default now(),
  criado_por uuid default auth.uid()
);
create table if not exists public.cautelas (
  num text primary key,
  recebedor text not null,
  responsavel text not null,
  data date not null,
  obs text,
  criado_em timestamptz not null default now(),
  criado_por uuid default auth.uid()
);
create table if not exists public.cautela_itens (
  id bigint generated always as identity primary key,
  cautela text not null references public.cautelas(num),
  cod text not null references public.ferramentas(cod),
  qtd integer not null check (qtd >= 1)
);
create table if not exists public.ferr_mov (
  id bigint generated always as identity primary key,
  tipo text not null check (tipo in ('Entrega','Devolução')),
  cod text not null references public.ferramentas(cod),
  qtd integer not null check (qtd >= 1),
  de text not null,
  para text not null,
  dh timestamp not null,
  prev date,
  obs text,
  cautela text references public.cautelas(num),
  criado_em timestamptz not null default now(),
  criado_por uuid default auth.uid()
);
create index if not exists ferr_mov_cod_idx on public.ferr_mov(cod);
create index if not exists cautela_itens_cau_idx on public.cautela_itens(cautela);

alter table public.ferramentas enable row level security;
alter table public.cautelas enable row level security;
alter table public.cautela_itens enable row level security;
alter table public.ferr_mov enable row level security;
-- leitura para quem tem ao menos uma das 3 abas; a gravação só passa pelas funções abaixo
create policy ferramentas_ver on public.ferramentas for select to authenticated using (public.pode_ver('ferr') or public.pode_ver('cau') or public.pode_ver('mov'));
create policy cautelas_ver on public.cautelas for select to authenticated using (public.pode_ver('ferr') or public.pode_ver('cau') or public.pode_ver('mov'));
create policy cautela_itens_ver on public.cautela_itens for select to authenticated using (public.pode_ver('ferr') or public.pode_ver('cau') or public.pode_ver('mov'));
create policy ferr_mov_ver on public.ferr_mov for select to authenticated using (public.pode_ver('ferr') or public.pode_ver('cau') or public.pode_ver('mov'));

create or replace function public.ferr_nova(p_desc text, p_cat text, p_marca text, p_qtd integer, p_estado text, p_ctrl text, p_loc text, p_status text)
returns text language plpgsql security definer set search_path = public as $$
declare v text; n integer;
begin
  if not public.pode_ver('ferr') then raise exception 'Sem permissão para cadastrar ferramentas'; end if;
  if coalesce(trim(p_desc),'') = '' or coalesce(trim(p_cat),'') = '' then raise exception 'Informe a descrição e a categoria'; end if;
  perform pg_advisory_xact_lock(7001);
  select coalesce(max(substring(cod from 5)::integer),0)+1 into n from public.ferramentas where cod ~ '^FER-[0-9]+$';
  v := 'FER-' || lpad(n::text,4,'0');
  insert into public.ferramentas(cod,descricao,categoria,marca,qtd,estado,controle,localizacao,status)
    values (v,trim(p_desc),trim(p_cat),nullif(trim(coalesce(p_marca,'')),''),coalesce(p_qtd,1),coalesce(p_estado,'Bom'),coalesce(p_ctrl,'Almoxarifado'),nullif(trim(coalesce(p_loc,'')),''),coalesce(p_status,'Disponível'));
  return v;
end $$;

create or replace function public.ferr_cautela(p_rec text, p_resp text, p_data date, p_obs text, p_itens jsonb)
returns text language plpgsql security definer set search_path = public as $$
declare v text; n integer; it jsonb; c text; q integer;
begin
  if not public.pode_ver('cau') then raise exception 'Sem permissão para registrar cautelas'; end if;
  if coalesce(trim(p_rec),'') = '' or coalesce(trim(p_resp),'') = '' then raise exception 'Informe o recebedor e o responsável da entrega'; end if;
  if p_data is null then raise exception 'Informe a data da entrega'; end if;
  if jsonb_typeof(p_itens) <> 'array' or jsonb_array_length(p_itens) = 0 then raise exception 'Escolha ao menos uma ferramenta'; end if;
  for it in select * from jsonb_array_elements(p_itens) loop
    c := it->>'cod'; q := coalesce((it->>'qtd')::integer,0);
    if q < 1 or not exists (select 1 from public.ferramentas where cod = c) then raise exception 'Ferramenta ou quantidade inválida (%)', c; end if;
  end loop;
  perform pg_advisory_xact_lock(7002);
  select coalesce(max(substring(num from 5)::integer),0)+1 into n from public.cautelas where num ~ '^CAU-[0-9]+$';
  v := 'CAU-' || lpad(n::text,3,'0');
  insert into public.cautelas(num,recebedor,responsavel,data,obs) values (v,trim(p_rec),trim(p_resp),p_data,nullif(trim(coalesce(p_obs,'')),''));
  for it in select * from jsonb_array_elements(p_itens) loop
    c := it->>'cod'; q := (it->>'qtd')::integer;
    insert into public.cautela_itens(cautela,cod,qtd) values (v,c,q);
    insert into public.ferr_mov(tipo,cod,qtd,de,para,dh,obs,cautela) values ('Entrega',c,q,trim(p_resp),trim(p_rec),p_data::timestamp,'Cautela '||v,v);
    update public.ferramentas set status = 'Sob cautela' where cod = c and qtd = 1;
  end loop;
  return v;
end $$;

create or replace function public.ferr_mov(p_tipo text, p_cod text, p_qtd integer, p_de text, p_para text, p_dh timestamp, p_prev date, p_obs text)
returns bigint language plpgsql security definer set search_path = public as $$
declare v bigint;
begin
  if not public.pode_ver('mov') then raise exception 'Sem permissão para registrar entregas e devoluções'; end if;
  if p_tipo not in ('Entrega','Devolução') then raise exception 'Tipo inválido'; end if;
  if coalesce(p_qtd,0) < 1 then raise exception 'A quantidade deve ser 1 ou mais'; end if;
  if coalesce(trim(p_de),'') = '' or coalesce(trim(p_para),'') = '' then raise exception 'Informe quem entrega e quem recebe'; end if;
  if p_dh is null then raise exception 'Informe a data e a hora'; end if;
  if not exists (select 1 from public.ferramentas where cod = p_cod) then raise exception 'Ferramenta não encontrada'; end if;
  insert into public.ferr_mov(tipo,cod,qtd,de,para,dh,prev,obs)
    values (p_tipo,p_cod,p_qtd,trim(p_de),trim(p_para),p_dh,case when p_tipo='Entrega' then p_prev end,nullif(trim(coalesce(p_obs,'')),''))
    returning id into v;
  update public.ferramentas set status = case when p_tipo='Entrega' then 'Em uso' else 'Disponível' end where cod = p_cod and qtd = 1;
  return v;
end $$;

revoke all on function public.ferr_nova(text,text,text,integer,text,text,text,text) from public, anon;
revoke all on function public.ferr_cautela(text,text,date,text,jsonb) from public, anon;
revoke all on function public.ferr_mov(text,text,integer,text,text,timestamp,date,text) from public, anon;
grant execute on function public.ferr_nova(text,text,text,integer,text,text,text,text) to authenticated;
grant execute on function public.ferr_cautela(text,text,date,text,jsonb) to authenticated;
grant execute on function public.ferr_mov(text,text,integer,text,text,timestamp,date,text) to authenticated;
