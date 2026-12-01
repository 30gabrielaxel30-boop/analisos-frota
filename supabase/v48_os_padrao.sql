-- v4.8: base de OS no formato padrão (uma linha por OS x serviço x técnico, com tipo de manutenção,
-- pausas, interna/externa e valor). A tabela os_linhas continua alimentada, para as telas atuais.

create table if not exists public.os_servicos (
  id bigint generated always as identity primary key,
  os text not null,
  status text,
  tipo_manutencao text,
  servico text,
  abertura_data date, abertura_hora text,
  conclusao_data date, conclusao_hora text,
  horas_pausa numeric, motivo_pausa text, categoria_pausa text,
  tecnico text,
  horas_apontadas numeric,
  interna_externa text,
  fechamento_data date, fechamento_hora text,
  valor_os numeric,
  placa text, marca text, modelo text, tipo_veiculo text,
  km numeric,
  alerta text
);
create index if not exists os_servicos_os_idx on public.os_servicos(os);
create index if not exists os_servicos_placa_idx on public.os_servicos(placa);

alter table public.os_servicos enable row level security;
create policy os_servicos_ver on public.os_servicos for select to authenticated using (public.eh_ativo());

-- p_servicos: array de arrays, na ordem das colunas acima (sem o id).
-- p_legado: as mesmas linhas no formato antigo (data, os, placa, tecnico, minutos, tempo, tarefas).
create or replace function public.substituir_os_padrao(p_servicos jsonb, p_legado jsonb, p_arquivo text, p_ini date, p_fim date)
returns integer language plpgsql security definer set search_path = public as $$
declare n integer;
begin
  if not public.eh_admin() then raise exception 'Somente administradores podem atualizar a base de OS'; end if;
  if jsonb_typeof(p_servicos) <> 'array' or jsonb_array_length(p_servicos) = 0 then raise exception 'Base vazia: nada foi alterado'; end if;
  delete from public.os_servicos where true;
  insert into public.os_servicos(os,status,tipo_manutencao,servico,abertura_data,abertura_hora,conclusao_data,conclusao_hora,
      horas_pausa,motivo_pausa,categoria_pausa,tecnico,horas_apontadas,interna_externa,fechamento_data,fechamento_hora,
      valor_os,placa,marca,modelo,tipo_veiculo,km,alerta)
    select nullif(e->>0,''), nullif(e->>1,''), nullif(e->>2,''), nullif(e->>3,''),
      nullif(e->>4,'')::date, nullif(e->>5,''), nullif(e->>6,'')::date, nullif(e->>7,''),
      nullif(e->>8,'')::numeric, nullif(e->>9,''), nullif(e->>10,''), nullif(e->>11,''), nullif(e->>12,'')::numeric,
      nullif(e->>13,''), nullif(e->>14,'')::date, nullif(e->>15,''), nullif(e->>16,'')::numeric,
      nullif(e->>17,''), nullif(e->>18,''), nullif(e->>19,''), nullif(e->>20,''), nullif(e->>21,'')::numeric, nullif(e->>22,'')
    from jsonb_array_elements(p_servicos) e;
  get diagnostics n = row_count;
  delete from public.os_linhas where true;
  insert into public.os_linhas(data,os,placa,tecnico,minutos,tempo,tarefas)
    select e->>0, e->>1, e->>2, e->>3, e->>4, e->>5, e->>6 from jsonb_array_elements(p_legado) e;
  insert into public.cargas(tipo,arquivo,linhas,periodo_ini,periodo_fim,feito_por_email)
    values ('os',p_arquivo,n,p_ini,p_fim,(select email from public.perfis where id = auth.uid()));
  return n;
end $$;
