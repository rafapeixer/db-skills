-- +goose Up
SET LOCAL lock_timeout = '3s';
ALTER TABLE orders ADD CONSTRAINT orders_status_not_null CHECK (status IS NOT NULL) NOT VALID;

-- +goose Down
SET LOCAL lock_timeout = '3s';
ALTER TABLE orders DROP CONSTRAINT orders_status_not_null;
