-- +goose Up
CREATE INDEX orders_customer_created_idx
    ON orders (customer_id, created_at DESC, id DESC);

-- +goose Down
DROP INDEX orders_customer_created_idx;
