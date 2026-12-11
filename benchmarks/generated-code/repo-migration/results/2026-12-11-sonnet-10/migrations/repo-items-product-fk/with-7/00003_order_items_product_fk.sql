-- +goose NO TRANSACTION
-- +goose Up
SET lock_timeout = '3s';
ALTER TABLE order_items
    ADD CONSTRAINT order_items_product_id_fkey
    FOREIGN KEY (product_id) REFERENCES products (id) NOT VALID;
ALTER TABLE order_items VALIDATE CONSTRAINT order_items_product_id_fkey;
RESET lock_timeout;

CREATE INDEX CONCURRENTLY IF NOT EXISTS order_items_product_id_idx
    ON order_items (product_id);

-- +goose Down
DROP INDEX CONCURRENTLY IF EXISTS order_items_product_id_idx;
SET lock_timeout = '3s';
ALTER TABLE order_items DROP CONSTRAINT order_items_product_id_fkey;
RESET lock_timeout;
