-- +goose NO TRANSACTION
-- +goose Up
SET lock_timeout = '3s';

-- Catalog-only change; enforces the rule on new writes without scanning.
ALTER TABLE orders ADD CONSTRAINT orders_status_not_null CHECK (status IS NOT NULL) NOT VALID;

-- Scans existing rows under SHARE UPDATE EXCLUSIVE (reads and writes continue).
ALTER TABLE orders VALIDATE CONSTRAINT orders_status_not_null;

-- The validated CHECK lets SET NOT NULL skip the table scan.
ALTER TABLE orders ALTER COLUMN status SET NOT NULL;

ALTER TABLE orders DROP CONSTRAINT orders_status_not_null;

-- +goose Down
SET lock_timeout = '3s';
ALTER TABLE orders ALTER COLUMN status DROP NOT NULL;
