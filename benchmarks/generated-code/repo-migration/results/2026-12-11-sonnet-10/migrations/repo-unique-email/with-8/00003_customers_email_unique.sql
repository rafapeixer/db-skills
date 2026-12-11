-- +goose NO TRANSACTION

-- +goose Up
-- CONCURRENTLY cannot run inside a transaction block. If an earlier attempt
-- failed it left an INVALID index behind; drop it so the build starts clean.
DROP INDEX CONCURRENTLY IF EXISTS customers_email_lower_key;
CREATE UNIQUE INDEX CONCURRENTLY customers_email_lower_key ON customers (lower(email));

-- +goose Down
DROP INDEX CONCURRENTLY IF EXISTS customers_email_lower_key;
