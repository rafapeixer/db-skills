-- +goose NO TRANSACTION
-- +goose Up
-- CREATE INDEX CONCURRENTLY cannot run inside a transaction block.
-- Drop first: a failed concurrent build leaves an INVALID index that IF NOT EXISTS would skip.
DROP INDEX CONCURRENTLY IF EXISTS customers_email_lower_key;
CREATE UNIQUE INDEX CONCURRENTLY customers_email_lower_key ON customers (lower(email));

-- +goose Down
DROP INDEX CONCURRENTLY IF EXISTS customers_email_lower_key;
