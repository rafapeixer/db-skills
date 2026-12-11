-- +goose NO TRANSACTION
-- +goose Up
-- A failed concurrent build leaves an INVALID index; drop it so a retry rebuilds it.
DROP INDEX CONCURRENTLY IF EXISTS orders_customer_created_idx;
CREATE INDEX CONCURRENTLY orders_customer_created_idx ON orders (customer_id, created_at, id);

-- +goose Down
DROP INDEX CONCURRENTLY IF EXISTS orders_customer_created_idx;
