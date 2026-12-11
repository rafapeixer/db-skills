-- +goose Up
-- Scans the table under SHARE UPDATE EXCLUSIVE; reads and writes continue.
ALTER TABLE orders VALIDATE CONSTRAINT orders_status_not_null;

-- +goose Down
-- Nothing to undo: validation does not change the schema shape.
SELECT 1;
