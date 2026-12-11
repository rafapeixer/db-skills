-- +goose NO TRANSACTION
-- +goose Up
SET lock_timeout = '3s';

-- Catalog-only change; enforced for new writes, existing rows not scanned yet.
ALTER TABLE order_items
    ADD CONSTRAINT order_items_product_id_fkey
    FOREIGN KEY (product_id) REFERENCES products (id) NOT VALID;

-- Scans existing rows under SHARE UPDATE EXCLUSIVE (reads and writes continue).
-- Fails if orphaned product_id values exist; fix the data and rerun.
ALTER TABLE order_items VALIDATE CONSTRAINT order_items_product_id_fkey;

-- Index the FK column (needed for product deletes and joins).
DROP INDEX CONCURRENTLY IF EXISTS order_items_product_id_idx;
CREATE INDEX CONCURRENTLY order_items_product_id_idx ON order_items (product_id);

-- +goose Down
SET lock_timeout = '3s';
DROP INDEX CONCURRENTLY IF EXISTS order_items_product_id_idx;
ALTER TABLE order_items DROP CONSTRAINT order_items_product_id_fkey;
