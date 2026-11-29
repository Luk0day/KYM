-- B22 · Resolução de conflitos: ordem encerrada não volta atrás
--
-- Com o app offline, o técnico pode concluir ou editar uma ordem que o gestor
-- já concluiu ou cancelou no app dele. Sem regra, o último a sincronizar
-- desfaria o trabalho do outro sem ninguém saber.
--
-- Regra: uma ordem `concluida` ou `cancelada` só é alterada pelo gestor. Para
-- qualquer outro perfil, o update é recusado com o SQLSTATE `KY409`, que o
-- app reconhece como conflito: descarta a alteração local, baixa a versão do
-- servidor e avisa o usuário (em vez de tentar de novo, como faria com outro
-- erro).
--
-- A regra fica no banco, e não no app, para valer para qualquer cliente.
-- Checklist, fotos, assinatura e visitas não passam por aqui: são só
-- inserções de quem está na loja, e o trabalho feito numa ordem cancelada
-- continua sendo registrado.

create or replace function guard_closed_order() returns trigger
language plpgsql set search_path = public as $$
begin
  if old.status in ('concluida', 'cancelada') and not is_gestor() then
    raise exception 'a ordem % está %, só o gestor pode alterá-la',
        old.id, old.status
      using errcode = 'KY409',
            hint = 'order_closed';
  end if;
  return new;
end $$;

drop trigger if exists maintenance_orders_guard_closed on maintenance_orders;
create trigger maintenance_orders_guard_closed
  before update on maintenance_orders
  for each row execute function guard_closed_order();
