-- +goose NO TRANSACTION

-- +goose Up
SET lock_timeout = '5s';
DROP INDEX CONCURRENTLY IF EXISTS orders_customer_created_idx;
CREATE INDEX CONCURRENTLY orders_customer_created_idx ON orders (customer_id, created_at, id);

-- +goose Down
DROP INDEX CONCURRENTLY IF EXISTS orders_customer_created_idx;
