-- +goose NO TRANSACTION

-- +goose Up
SET lock_timeout = '5s';
-- Clear any INVALID leftover from a failed earlier attempt (IF NOT EXISTS would skip the rebuild).
DROP INDEX CONCURRENTLY IF EXISTS customers_email_lower_key;
CREATE UNIQUE INDEX CONCURRENTLY customers_email_lower_key ON customers (lower(email));

-- +goose Down
SET lock_timeout = '5s';
DROP INDEX CONCURRENTLY IF EXISTS customers_email_lower_key;
