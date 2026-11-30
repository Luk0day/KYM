-- B05 · Roteiro de teste do status da ordem e das visitas
--
-- Pré-requisitos: migrations aplicadas (até 20261129200000) e
-- supabase/seed.sql executado, com os usuários tecnico, tecnico2, gestor e
-- lojista @kym.test.
--
-- Como rodar: cole o arquivo inteiro no SQL Editor do Supabase e execute.
-- Funciona como o rls_checklist.sql: troca request.jwt.claims e o papel para
-- authenticated, confere cada regra e para com FALHOU e a regra se alguma
-- não valer. Se todas passarem, o resultado é STATUS E VISITAS OK. As
-- escritas de teste são desfeitas no fim e nenhum dado fica no banco.

do $$
declare
  v_tecnico  uuid;
  v_gestor   uuid;
  v_lojista  uuid;

  c_centro     constant uuid := '00000000-0000-4000-8000-0000000000a1';
  c_boa_viagem constant uuid := '00000000-0000-4000-8000-0000000000a2';
  c_shopping   constant uuid := '00000000-0000-4000-8000-0000000000a3';
  c_ordem      constant uuid := '00000000-0000-4000-8000-0000000000f2';
  c_ordem2     constant uuid := '00000000-0000-4000-8000-0000000000f4';

  v_visita uuid;
  v_inicio timestamptz;
  v_fim    timestamptz;
  v_status order_status;
  n int;
begin
  select id into v_tecnico from auth.users where email = 'tecnico@kym.test';
  select id into v_gestor  from auth.users where email = 'gestor@kym.test';
  select id into v_lojista from auth.users where email = 'lojista@kym.test';

  if v_tecnico is null or v_gestor is null or v_lojista is null then
    raise exception 'FALHOU: rode antes o supabase/seed.sql com os usuários de teste.';
  end if;

  begin
    delete from visits where technician_id = v_tecnico;

    perform set_config('request.jwt.claims',
      json_build_object('sub', v_tecnico, 'role', 'authenticated')::text, true);
    set local role authenticated;

    begin
      update maintenance_orders set status = 'cancelada' where id = c_ordem;
      raise exception 'FALHOU: técnico cancelou a ordem';
    exception when insufficient_privilege then null;
    end;

    begin
      update maintenance_orders set status = 'concluida' where id = c_ordem;
      raise exception 'FALHOU: técnico pulou de agendada para concluída';
    exception when insufficient_privilege then null;
    end;

    update maintenance_orders
       set notes = 'anotação', started_at = '2020-01-01', completed_at = '2020-01-02'
     where id = c_ordem;
    get diagnostics n = row_count;
    if n <> 1 then raise exception 'FALHOU: técnico não anotou na própria ordem'; end if;
    select started_at, completed_at into v_inicio, v_fim
      from maintenance_orders where id = c_ordem;
    if v_inicio is not null or v_fim is not null then
      raise exception 'FALHOU: técnico gravou datas de execução sem mudar o status';
    end if;

    update maintenance_orders
       set status = 'em_andamento', started_at = now() + interval '1 day'
     where id = c_ordem;
    select started_at into v_inicio from maintenance_orders where id = c_ordem;
    if v_inicio is null or v_inicio > now() then
      raise exception 'FALHOU: início da ordem ficou no futuro ou vazio (%)', v_inicio;
    end if;

    update maintenance_orders
       set status = 'em_andamento', started_at = '2020-01-01'
     where id = c_ordem;
    select started_at into v_fim from maintenance_orders where id = c_ordem;
    if v_fim is distinct from v_inicio then
      raise exception 'FALHOU: técnico reescreveu o início da ordem';
    end if;

    begin
      update maintenance_orders set status = 'agendada' where id = c_ordem;
      raise exception 'FALHOU: técnico voltou a ordem de em andamento para agendada';
    exception when insufficient_privilege then null;
    end;

    update maintenance_orders
       set status = 'concluida', completed_at = '2000-01-01'
     where id = c_ordem;
    select completed_at into v_fim from maintenance_orders where id = c_ordem;
    if v_fim is null or v_fim < v_inicio or v_fim > now() then
      raise exception 'FALHOU: conclusão fora do intervalo (início %, fim %)', v_inicio, v_fim;
    end if;

    begin
      update maintenance_orders set status = 'em_andamento' where id = c_ordem;
      raise exception 'FALHOU: técnico reabriu a ordem concluída';
    exception
      when insufficient_privilege then null;
      when sqlstate 'KY409' then null;
    end;

    insert into visits (store_id, technician_id, checked_in_at)
    values (c_boa_viagem, v_tecnico, now() + interval '1 day')
    returning id, checked_in_at into v_visita, v_inicio;
    if v_inicio > now() then
      raise exception 'FALHOU: check-in ficou no futuro (%)', v_inicio;
    end if;

    begin
      insert into visits (store_id, technician_id) values (c_centro, v_tecnico);
      raise exception 'FALHOU: técnico ficou com duas visitas abertas';
    exception when unique_violation then null;
    end;

    begin
      update visits set store_id = c_centro where id = v_visita;
      raise exception 'FALHOU: técnico mudou a loja da visita';
    exception when insufficient_privilege then null;
    end;

    begin
      update visits set store_id = c_shopping where id = v_visita;
      raise exception 'FALHOU: técnico levou a visita para loja sem acesso';
    exception when insufficient_privilege then null;
    end;

    begin
      update visits set checked_in_at = now() - interval '3 hours' where id = v_visita;
      raise exception 'FALHOU: técnico reescreveu o horário do check-in';
    exception when insufficient_privilege then null;
    end;

    update visits set checked_out_at = v_inicio - interval '1 day' where id = v_visita;
    select checked_out_at into v_fim from visits where id = v_visita;
    if v_fim is null or v_fim < v_inicio or v_fim > now() then
      raise exception 'FALHOU: check-out fora do intervalo (check-in %, check-out %)', v_inicio, v_fim;
    end if;

    update visits set checked_out_at = now() - interval '10 days' where id = v_visita;
    select checked_out_at into v_inicio from visits where id = v_visita;
    if v_inicio is distinct from v_fim then
      raise exception 'FALHOU: técnico reescreveu o check-out';
    end if;

    insert into visits (store_id, technician_id) values (c_centro, v_tecnico);

    reset role;

    perform set_config('request.jwt.claims',
      json_build_object('sub', v_lojista, 'role', 'authenticated')::text, true);
    set local role authenticated;
    begin
      insert into visits (store_id, technician_id) values (c_shopping, v_lojista);
      raise exception 'FALHOU: lojista registrou visita';
    exception when insufficient_privilege then null;
    end;
    reset role;

    perform set_config('request.jwt.claims',
      json_build_object('sub', v_gestor, 'role', 'authenticated')::text, true);
    set local role authenticated;
    update maintenance_orders set status = 'cancelada' where id = c_ordem2;
    update maintenance_orders set status = 'agendada' where id = c_ordem2;
    select status into v_status from maintenance_orders where id = c_ordem2;
    if v_status <> 'agendada' then
      raise exception 'FALHOU: gestor não mudou o status livremente';
    end if;
    reset role;

    raise exception 'STATUS_OK_ROLLBACK';
  exception
    when others then
      if sqlerrm = 'STATUS_OK_ROLLBACK' then
        return;
      end if;
      raise;
  end;
end $$;

select 'STATUS E VISITAS OK' as resultado;
