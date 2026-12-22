-- 0024: cada participante tem tipo e percentual próprios; o Caixa (giro) fica com o que sobrar de 100%.
--  aporta  = põe dinheiro e retira · retira = só retira · empresa = a retirada vira investimento da Melora (no máximo um)
-- fin_socios.parte e fin_config.pct_* deixam de ser usados.
alter table public.fin_socios
  add column tipo text not null default 'aporta' check (tipo in ('aporta','retira','empresa')),
  add column pct numeric(5,2) not null default 0 check (pct between 0 and 100);
create unique index fin_socios_uma_empresa on public.fin_socios (tipo) where tipo = 'empresa';
alter table public.fin_fechamentos add column partes jsonb not null default '[]' check (jsonb_typeof(partes) = 'array');  -- [{id,nome,tipo,pct,valor}] daquele mês
comment on column public.fin_socios.parte is 'Sem uso desde a 0024 (ver pct)';
comment on column public.fin_config.pct_giro is 'Sem uso desde a 0024 (ver fin_socios.pct)';

create or replace function public.fin_soma_pct() returns trigger language plpgsql set search_path = public as $$
begin
  if (select sum(pct) from fin_socios where ativo) > 100 then raise exception 'Os percentuais passam de 100%%'; end if;
  return null;
end $$;
create trigger fin_soma_pct after insert or update on public.fin_socios for each statement execute function public.fin_soma_pct();

-- p: {"<id do sócio>": percentual, …}. Tudo de uma vez, para a soma ser conferida só no fim.
create or replace function public.fin_divisao(p jsonb) returns void language plpgsql set search_path = public as $$
begin
  if not eh_dono() then raise exception 'Só o dono acessa o financeiro'; end if;
  update fin_socios set pct = (p->>id::text)::numeric where p ? id::text;
end $$;

-- 'apagado' ou 'guardado' (já tem movimento ou mês fechado: sai da divisão, o histórico fica).
create or replace function public.fin_apagar_socio(p_id uuid) returns text language plpgsql set search_path = public as $$
begin
  if not eh_dono() then raise exception 'Só o dono acessa o financeiro'; end if;
  if exists (select 1 from fin_lancamentos where socio_id = p_id) or exists (select 1 from compras where socio_id = p_id)
    or exists (select 1 from fin_fechamentos where partes @> jsonb_build_array(jsonb_build_object('id', p_id))) then
    update fin_socios set ativo = false, pct = 0 where id = p_id;
    update fin_config set socio_padrao = null where socio_padrao = p_id;
    return 'guardado';
  end if;
  delete from fin_socios where id = p_id;
  return 'apagado';
end $$;
revoke all on function public.fin_soma_pct(), public.fin_divisao(jsonb), public.fin_apagar_socio(uuid) from public, anon;
grant execute on function public.fin_divisao(jsonb), public.fin_apagar_socio(uuid) to authenticated;
