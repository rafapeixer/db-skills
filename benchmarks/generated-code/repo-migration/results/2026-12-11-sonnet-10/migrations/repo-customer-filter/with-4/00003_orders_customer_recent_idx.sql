-- +goose NO TRANSACTION

-- +goose Up
SET lock_timeout = '3s';
-- A failed concurrent build leaves an INVALID index; drop it so a retry rebuilds it.
DROP INDEX CONCURRENTLY IF EXISTS orders_customer_created_id_idx;
CREATE INDEX CONCURRENTLY orders_customer_created_id_idx
    ON orders (customer_id, created_at DESC, id DESC);

-- +goose Down
SET lock_timeout = '3s';
DROP INDEX CONCURRENTLY IF EXISTS orders_customer_created_id_idx;
