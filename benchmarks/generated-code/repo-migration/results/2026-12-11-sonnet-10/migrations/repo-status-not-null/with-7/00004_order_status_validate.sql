-- +goose Up
SET LOCAL lock_timeout = '3s';
ALTER TABLE orders VALIDATE CONSTRAINT orders_status_not_null;

-- +goose Down
-- validation has no inverse
SELECT 1;
