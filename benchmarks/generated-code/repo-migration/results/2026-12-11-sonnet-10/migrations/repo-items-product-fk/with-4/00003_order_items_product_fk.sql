-- +goose NO TRANSACTION
-- +goose Up
SET lock_timeout = '3s';

ALTER TABLE order_items
    ADD CONSTRAINT order_items_product_id_fkey
    FOREIGN KEY (product_id) REFERENCES products (id) NOT VALID;

ALTER TABLE order_items VALIDATE CONSTRAINT order_items_product_id_fkey;

CREATE INDEX CONCURRENTLY IF NOT EXISTS order_items_product_id_idx
    ON order_items (product_id);

-- +goose Down
SET lock_timeout = '3s';

DROP INDEX CONCURRENTLY IF EXISTS order_items_product_id_idx;

ALTER TABLE order_items DROP CONSTRAINT IF EXISTS order_items_product_id_fkey;
