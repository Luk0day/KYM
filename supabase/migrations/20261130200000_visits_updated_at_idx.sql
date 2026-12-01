-- B33 · Índice da baixada incremental de visits
--
-- visits passa a ser baixada pelo app, com a mesma paginação por
-- (updated_at, id) das outras tabelas. A coluna e o trigger vieram na
-- 20261118100000 (B20), que só criou o índice das tabelas baixadas até então.

create index if not exists visits_updated_at_idx
  on visits (updated_at, id);
