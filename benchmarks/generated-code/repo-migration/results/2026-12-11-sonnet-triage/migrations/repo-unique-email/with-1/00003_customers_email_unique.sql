-- +goose NO TRANSACTION

-- +goose Up
SET lock_timeout = '5s';
-- A failed concurrent build leaves an INVALID index behind; clear it before retrying.
DROP INDEX CONCURRENTLY IF EXISTS customers_email_lower_key;
CREATE UNIQUE INDEX CONCURRENTLY customers_email_lower_key ON customers (lower(email));
RESET lock_timeout;

-- +goose Down
SET lock_timeout = '5s';
DROP INDEX CONCURRENTLY IF EXISTS customers_email_lower_key;
RESET lock_timeout;
