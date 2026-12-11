-- +goose NO TRANSACTION

-- +goose Up
SET lock_timeout = '3s';
-- A failed concurrent build leaves an INVALID index behind; clear it so a retry rebuilds.
DROP INDEX CONCURRENTLY IF EXISTS customers_email_lower_key;
CREATE UNIQUE INDEX CONCURRENTLY customers_email_lower_key ON customers (lower(email));

-- +goose Down
SET lock_timeout = '3s';
DROP INDEX CONCURRENTLY IF EXISTS customers_email_lower_key;
