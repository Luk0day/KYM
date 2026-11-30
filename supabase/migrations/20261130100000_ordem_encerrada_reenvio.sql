-- B22 · Ordem encerrada: reenvio e painel não são conflito
--
-- A 20261129100000 já foi aplicada e não é editada. Esta corrige dois casos
-- em que o guard_closed_order recusava sem haver conflito:
--
--  1. Reenvio da mesma alteração. O app envia `status = concluida`, o
--     servidor grava, mas a resposta se perde (o envio desiste em 20 s). O
--     item volta para a fila e é reenviado; como agora old.status já é
--     `concluida`, o update era recusado com KY409 e o técnico lia que outra
--     pessoa tinha descartado o trabalho dele. Agora, se o update não muda
--     nada do que está gravado, ele passa.
--
--     started_at, completed_at e updated_at ficam fora da comparação: o
--     guard_order_execution (20261129200000) ajusta as datas de execução
--     quando o relógio do aparelho está adiantado, então a linha gravada pode
--     ter datas diferentes das reenviadas; e, com o status igual, esse mesmo
--     trigger devolve as datas gravadas, então ignorá-las aqui não deixa o
--     técnico mudar nada. O updated_at é do servidor.
--
--     Qualquer outra diferença (anotação nova, outro status) continua sendo
--     conflito: a ordem encerrada é a versão que vale.
--
--  2. Sem usuário logado (SQL Editor, service role), is_gestor() é falso e
--     o update de uma ordem encerrada era recusado. Agora passa, como no
--     guard_order_update e no guard_order_execution.
--
-- Ordem dos triggers before update (alfabética): guard_closed, guard_status,
-- guard_update e updated_at. Este roda primeiro, com o updated_at ainda
-- antigo.

create or replace function guard_closed_order() returns trigger
language plpgsql set search_path = public as $$
declare
  incoming maintenance_orders;
begin
  if auth.uid() is null or is_gestor() then
    return new;
  end if;

  if old.status not in ('concluida', 'cancelada') then
    return new;
  end if;

  incoming := new;
  incoming.started_at := old.started_at;
  incoming.completed_at := old.completed_at;
  incoming.updated_at := old.updated_at;
  if incoming is not distinct from old then
    return new;
  end if;

  raise exception 'a ordem % está %, só o gestor pode alterá-la',
      old.id, old.status
    using errcode = 'KY409',
          hint = 'order_closed';
end $$;
