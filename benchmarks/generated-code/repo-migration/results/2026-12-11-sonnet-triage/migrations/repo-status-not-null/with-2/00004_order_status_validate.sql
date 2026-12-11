-- +goose Up
-- Scans the table but only takes SHARE UPDATE EXCLUSIVE, so reads and writes continue.
ALTER TABLE orders VALIDATE CONSTRAINT orders_status_not_null;

-- +goose Down
-- Nothing to undo: validation has no inverse; 00003 drops the constraint.
SELECT 1;
