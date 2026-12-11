-- +goose NO TRANSACTION
-- +goose Up
SET lock_timeout = '3s';

ALTER TABLE orders ADD CONSTRAINT orders_status_not_null CHECK (status IS NOT NULL) NOT VALID;

ALTER TABLE orders VALIDATE CONSTRAINT orders_status_not_null;

-- Scan is skipped because the validated CHECK proves no NULLs exist.
ALTER TABLE orders ALTER COLUMN status SET NOT NULL;

ALTER TABLE orders DROP CONSTRAINT orders_status_not_null;

-- +goose Down
SET lock_timeout = '3s';

ALTER TABLE orders ALTER COLUMN status DROP NOT NULL;
