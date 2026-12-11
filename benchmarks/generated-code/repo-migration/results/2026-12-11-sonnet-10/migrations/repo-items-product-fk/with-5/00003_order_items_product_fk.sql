-- +goose NO TRANSACTION
-- +goose Up
SET lock_timeout = '3s';

-- Catalog-only change; enforced for new writes, existing rows checked below.
ALTER TABLE order_items
    ADD CONSTRAINT order_items_product_id_fkey
    FOREIGN KEY (product_id) REFERENCES products (id) NOT VALID;

-- Full scan under SHARE UPDATE EXCLUSIVE; reads and writes continue.
ALTER TABLE order_items VALIDATE CONSTRAINT order_items_product_id_fkey;

-- Index the FK column (CONCURRENTLY: must run outside a transaction).
DROP INDEX CONCURRENTLY IF EXISTS order_items_product_id_idx;
CREATE INDEX CONCURRENTLY order_items_product_id_idx ON order_items (product_id);

-- +goose Down
DROP INDEX CONCURRENTLY IF EXISTS order_items_product_id_idx;
ALTER TABLE order_items DROP CONSTRAINT order_items_product_id_fkey;
