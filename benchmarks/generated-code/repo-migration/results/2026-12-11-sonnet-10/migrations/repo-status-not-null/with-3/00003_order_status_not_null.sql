-- +goose NO TRANSACTION

-- +goose Up
SET lock_timeout = '3s';

-- Catalog-only change; new writes are checked, existing rows are not scanned.
ALTER TABLE orders ADD CONSTRAINT orders_status_not_null CHECK (status IS NOT NULL) NOT VALID;

-- Full scan under SHARE UPDATE EXCLUSIVE: reads and writes continue.
ALTER TABLE orders VALIDATE CONSTRAINT orders_status_not_null;

-- Skips the table scan because the validated CHECK proves no NULLs.
ALTER TABLE orders ALTER COLUMN status SET NOT NULL;

ALTER TABLE orders DROP CONSTRAINT orders_status_not_null;

-- +goose Down
SET lock_timeout = '3s';
ALTER TABLE orders ALTER COLUMN status DROP NOT NULL;
