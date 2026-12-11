-- +goose NO TRANSACTION

-- +goose Up
SET lock_timeout = '5s';
-- Clear any invalid leftover from a failed earlier attempt.
DROP INDEX CONCURRENTLY IF EXISTS customers_email_lower_key;
CREATE UNIQUE INDEX CONCURRENTLY customers_email_lower_key ON customers (lower(email));

-- +goose Down
SET lock_timeout = '5s';
DROP INDEX CONCURRENTLY IF EXISTS customers_email_lower_key;
