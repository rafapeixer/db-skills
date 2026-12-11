-- +goose Up
CREATE UNIQUE INDEX customers_email_lower_key ON customers (lower(email));

-- +goose Down
DROP INDEX customers_email_lower_key;
