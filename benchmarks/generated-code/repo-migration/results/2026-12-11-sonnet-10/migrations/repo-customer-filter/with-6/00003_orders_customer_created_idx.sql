-- +goose NO TRANSACTION
-- +goose Up
SET lock_timeout = '5s';
-- Drop first: a failed concurrent build leaves an INVALID index that IF NOT EXISTS would skip.
DROP INDEX CONCURRENTLY IF EXISTS orders_customer_created_idx;
CREATE INDEX CONCURRENTLY orders_customer_created_idx
    ON orders (customer_id, created_at DESC, id DESC);

-- +goose Down
SET lock_timeout = '5s';
DROP INDEX CONCURRENTLY IF EXISTS orders_customer_created_idx;
