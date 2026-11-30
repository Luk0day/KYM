-- B22 · Roteiro de teste da ordem encerrada (conflitos)
--
-- Pré-requisitos: migrations aplicadas (até 20261130100000) e
-- supabase/seed.sql executado, com os usuários tecnico, tecnico2, gestor e
-- lojista @kym.test.
--
-- Como rodar: cole o arquivo inteiro no SQL Editor do Supabase e execute.
-- Funciona como o rls_status_e_visitas.sql: troca request.jwt.claims e o
-- papel para authenticated, confere cada regra e para com FALHOU e a regra se
-- alguma não valer. Se todas passarem, o resultado é ORDEM ENCERRADA OK. As
-- escritas de teste são desfeitas no fim e nenhum dado fica no banco.

do $$
declare
  v_tecnico  uuid;
  v_tecnico2 uuid;
  v_gestor   uuid;

  c_ordem  constant uuid := '00000000-0000-4000-8000-0000000000f2';
  c_ordem2 constant uuid := '00000000-0000-4000-8000-0000000000f4';

  v_fim    timestamptz;
  v_notes  text;
  n int;
begin
  select id into v_tecnico  from auth.users where email = 'tecnico@kym.test';
  select id into v_tecnico2 from auth.users where email = 'tecnico2@kym.test';
  select id into v_gestor   from auth.users where email = 'gestor@kym.test';

  if v_tecnico is null or v_tecnico2 is null or v_gestor is null then
    raise exception 'FALHOU: rode antes o supabase/seed.sql com os usuários de teste.';
  end if;

  begin
    -- Técnico conclui a própria ordem, com o relógio do aparelho adiantado.
    perform set_config('request.jwt.claims',
      json_build_object('sub', v_tecnico, 'role', 'authenticated')::text, true);
    set local role authenticated;

    update maintenance_orders set status = 'em_andamento' where id = c_ordem;
    update maintenance_orders
       set status = 'concluida', notes = 'filtro trocado',
           completed_at = now() + interval '1 hour'
     where id = c_ordem;
    select completed_at into v_fim from maintenance_orders where id = c_ordem;

    -- A resposta se perdeu e o app reenvia o mesmo update: não é conflito.
    update maintenance_orders
       set status = 'concluida', notes = 'filtro trocado',
           completed_at = now() + interval '1 hour'
     where id = c_ordem;
    get diagnostics n = row_count;
    if n <> 1 then
      raise exception 'FALHOU: reenvio da conclusão não atualizou a ordem';
    end if;
    if (select completed_at from maintenance_orders where id = c_ordem)
       is distinct from v_fim then
      raise exception 'FALHOU: reenvio mudou a data de conclusão';
    end if;

    -- Uma alteração nova numa ordem concluída continua sendo conflito.
    begin
      update maintenance_orders set notes = 'outra anotação' where id = c_ordem;
      raise exception 'FALHOU: técnico anotou numa ordem concluída';
    exception when sqlstate 'KY409' then null;
    end;

    begin
      update maintenance_orders set status = 'em_andamento' where id = c_ordem;
      raise exception 'FALHOU: técnico reabriu a ordem concluída';
    exception when sqlstate 'KY409' then null;
    end;

    reset role;

    -- Gestor cancela a ordem do tecnico2.
    perform set_config('request.jwt.claims',
      json_build_object('sub', v_gestor, 'role', 'authenticated')::text, true);
    set local role authenticated;
    update maintenance_orders set status = 'cancelada' where id = c_ordem2;
    reset role;

    -- tecnico2, que estava offline, tenta iniciar a ordem cancelada.
    perform set_config('request.jwt.claims',
      json_build_object('sub', v_tecnico2, 'role', 'authenticated')::text, true);
    set local role authenticated;
    begin
      update maintenance_orders set status = 'em_andamento' where id = c_ordem2;
      raise exception 'FALHOU: técnico mexeu numa ordem cancelada';
    exception when sqlstate 'KY409' then null;
    end;
    reset role;

    -- Gestor altera a ordem encerrada.
    perform set_config('request.jwt.claims',
      json_build_object('sub', v_gestor, 'role', 'authenticated')::text, true);
    set local role authenticated;
    update maintenance_orders set notes = 'revisado' where id = c_ordem;
    get diagnostics n = row_count;
    if n <> 1 then
      raise exception 'FALHOU: gestor não alterou a ordem concluída';
    end if;
    reset role;

    -- Sem usuário logado (SQL Editor, service role) a ordem encerrada também
    -- é alterada.
    perform set_config('request.jwt.claims', '', true);
    update maintenance_orders set notes = 'pelo painel' where id = c_ordem2;
    select notes into v_notes from maintenance_orders where id = c_ordem2;
    if v_notes is distinct from 'pelo painel' then
      raise exception 'FALHOU: o painel não alterou a ordem cancelada';
    end if;

    raise exception 'ENCERRADA_OK_ROLLBACK';
  exception
    when others then
      if sqlerrm = 'ENCERRADA_OK_ROLLBACK' then
        return;
      end if;
      raise;
  end;
end $$;

select 'ORDEM ENCERRADA OK' as resultado;
