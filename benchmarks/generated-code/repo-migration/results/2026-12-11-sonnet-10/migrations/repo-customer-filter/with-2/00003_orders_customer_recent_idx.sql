-- +goose NO TRANSACTION
-- +goose Up
SET lock_timeout = '3s';
CREATE INDEX CONCURRENTLY IF NOT EXISTS orders_customer_created_at_id_idx
    ON orders (customer_id, created_at DESC, id DESC);
RESET lock_timeout;

-- +goose Down
DROP INDEX CONCURRENTLY IF EXISTS orders_customer_created_at_id_idx;
