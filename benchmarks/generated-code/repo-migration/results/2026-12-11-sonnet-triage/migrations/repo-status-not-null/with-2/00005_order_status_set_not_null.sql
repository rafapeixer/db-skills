-- +goose Up
SET LOCAL lock_timeout = '3s';
-- The validated CHECK lets PostgreSQL skip the full-table scan here.
ALTER TABLE orders ALTER COLUMN status SET NOT NULL;
ALTER TABLE orders DROP CONSTRAINT orders_status_not_null;

-- +goose Down
SET LOCAL lock_timeout = '3s';
ALTER TABLE orders ADD CONSTRAINT orders_status_not_null CHECK (status IS NOT NULL) NOT VALID;
ALTER TABLE orders ALTER COLUMN status DROP NOT NULL;
