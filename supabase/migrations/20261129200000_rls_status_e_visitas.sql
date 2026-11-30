-- B05 · Status da ordem e visitas protegidos no banco
--
-- As migrations anteriores já foram aplicadas e não são editadas. Esta fecha
-- o que a revisão dos PRs da B33 e da B36 encontrou na RLS:
--
--  1. maintenance_orders (update): o trigger guard_order_update impede o
--     técnico de mudar loja, equipamento, tipo, responsável, autor e data,
--     mas não o status nem as datas de execução. O técnico atribuído podia
--     cancelar a ordem, voltar uma em andamento para agendada, pular direto
--     para concluída e reescrever started_at e completed_at. Agora, para quem
--     não é gestor, o status só avança (aberta ou agendada -> em_andamento ->
--     concluida), started_at só é gravado ao entrar em em_andamento e
--     completed_at só ao entrar em concluida, nunca no futuro.
--     Ordem concluída ou cancelada não volta atrás: isso é da B22
--     (guard_closed_order, erro KY409), que roda antes deste trigger.
--  2. visits (update): o técnico podia mudar a loja da visita (até para uma
--     loja sem acesso), o técnico e o horário do check-in depois do fato.
--     Agora só o check-out é preenchido, uma vez, entre o check-in e agora.
--  3. visits (insert): o horário do check-in vinha do aparelho sem limite.
--     Agora não fica no futuro. Horário no passado continua aceito, porque o
--     app funciona offline e envia a visita depois.
--  4. visits: nada impedia duas visitas abertas do mesmo técnico. Agora um
--     índice único parcial garante no máximo uma.
--
-- Fora daqui: a prova de presença do check-in. O QR da loja é fixo e o
-- técnico já lê stores.qr_token pela RLS (o leitor precisa dele no banco
-- local), então validar o token no servidor não impediria uma visita forjada.
-- Isso depende de uma decisão de produto (QR rotativo ou localização).
--
-- As datas fora do permitido são ajustadas, e não recusadas, para que um
-- envio repetido da outbox não fique preso tentando de novo. Mudança de
-- status, de loja, de técnico ou de check-in fora da regra é recusada com
-- 42501, como no restante da RLS.
--
-- Sem usuário logado (painel, sincronização pelo servidor) e para o gestor,
-- os triggers não bloqueiam.

create or replace function guard_order_execution() returns trigger
language plpgsql set search_path = public as $$
begin
  if auth.uid() is null or is_gestor() then
    return new;
  end if;

  if new.status is distinct from old.status and not (
       (old.status in ('aberta', 'agendada') and new.status = 'em_andamento')
    or (old.status = 'em_andamento' and new.status = 'concluida')
  ) then
    raise exception
      'Somente o gestor muda o status da ordem de % para %.',
      old.status, new.status
      using errcode = '42501';
  end if;

  if new.status = 'em_andamento' and old.status <> 'em_andamento' then
    new.started_at := least(coalesce(new.started_at, now()), now());
  else
    new.started_at := old.started_at;
  end if;

  if new.status = 'concluida' and old.status <> 'concluida' then
    new.completed_at := least(coalesce(new.completed_at, now()), now());
    if new.started_at is not null and new.completed_at < new.started_at then
      new.completed_at := new.started_at;
    end if;
  else
    new.completed_at := old.completed_at;
  end if;

  return new;
end $$;

drop trigger if exists maintenance_orders_guard_status on maintenance_orders;
create trigger maintenance_orders_guard_status
  before update on maintenance_orders
  for each row execute function guard_order_execution();

create or replace function guard_visit_write() returns trigger
language plpgsql set search_path = public as $$
begin
  if auth.uid() is null or is_gestor() then
    return new;
  end if;

  if tg_op = 'INSERT' then
    new.checked_in_at := least(coalesce(new.checked_in_at, now()), now());
    if new.checked_out_at is not null then
      new.checked_out_at :=
        least(greatest(new.checked_out_at, new.checked_in_at), now());
    end if;
    return new;
  end if;

  if new.store_id is distinct from old.store_id
     or new.technician_id is distinct from old.technician_id
     or new.checked_in_at is distinct from old.checked_in_at then
    raise exception
      'A loja, o técnico e o horário do check-in da visita não mudam.'
      using errcode = '42501';
  end if;

  if old.checked_out_at is not null then
    new.checked_out_at := old.checked_out_at;
  elsif new.checked_out_at is not null then
    new.checked_out_at :=
      least(greatest(new.checked_out_at, old.checked_in_at), now());
  end if;

  return new;
end $$;

drop trigger if exists visits_guard_write on visits;
create trigger visits_guard_write
  before insert or update on visits
  for each row execute function guard_visit_write();

-- Antes do índice, fecha visitas abertas repetidas, mantendo a mais recente
-- de cada técnico. O check-out fica igual ao check-in, para ficar claro que
-- foi encerrada pela migration.
with abertas as (
  select id,
         row_number() over (
           partition by technician_id
           order by checked_in_at desc, id desc
         ) as ordem
    from visits
   where checked_out_at is null
)
update visits v
   set checked_out_at = v.checked_in_at
  from abertas a
 where a.id = v.id
   and a.ordem > 1;

create unique index if not exists visits_one_open_per_technician
  on visits (technician_id)
  where checked_out_at is null;
