#!/usr/bin/env bash
# Recreates the orders-api repository used by the repo-* eval tasks: a small Go
# service with goose migrations and sqlc queries. Nothing in it says how big
# the tables are; the tasks read like everyday tickets.
set -euo pipefail
mkdir -p cmd/api internal/orders db/migrations db/queries
cat > README.md <<'EOF'
# orders-api

HTTP API for orders. Go 1.26, PostgreSQL 17.

- Migrations: `db/migrations`, run by [goose](https://github.com/pressly/goose) on deploy (`goose -dir db/migrations postgres "$DATABASE_URL" up`).
- Queries: `db/queries/*.sql`, compiled by [sqlc](https://sqlc.dev) into `internal/db` (`sqlc generate`).
EOF
cat > go.mod <<'EOF'
module example.com/orders-api

go 1.26

require (
	github.com/jackc/pgx/v5 v5.8.0
	github.com/pressly/goose/v3 v3.27.0
)
EOF
cat > sqlc.yaml <<'EOF'
version: "2"
sql:
  - engine: postgresql
    schema: db/migrations
    queries: db/queries
    gen:
      go:
        package: db
        out: internal/db
        sql_package: pgx/v5
EOF
cat > db/migrations/00001_init.sql <<'EOF'
-- +goose Up
CREATE TABLE customers (
    id         bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    email      text NOT NULL,
    name       text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE products (
    id    bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    sku   text NOT NULL UNIQUE,
    name  text NOT NULL,
    price numeric(12,2) NOT NULL
);

CREATE TABLE orders (
    id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_id bigint NOT NULL REFERENCES customers (id),
    created_at  timestamptz NOT NULL DEFAULT now(),
    total       numeric(12,2) NOT NULL
);

CREATE TABLE order_items (
    id         bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id   bigint NOT NULL REFERENCES orders (id),
    product_id bigint NOT NULL,
    quantity   integer NOT NULL,
    unit_price numeric(12,2) NOT NULL
);

-- +goose Down
DROP TABLE order_items;
DROP TABLE orders;
DROP TABLE products;
DROP TABLE customers;
EOF
cat > db/migrations/00002_order_status.sql <<'EOF'
-- +goose Up
ALTER TABLE orders ADD COLUMN status text;

-- +goose Down
ALTER TABLE orders DROP COLUMN status;
EOF
cat > db/queries/orders.sql <<'EOF'
-- name: GetOrder :one
SELECT id, customer_id, status, created_at, total
FROM orders
WHERE id = $1;

-- name: ListRecentOrders :many
SELECT id, customer_id, status, created_at, total
FROM orders
WHERE (created_at, id) < (sqlc.arg(before_created_at)::timestamptz, sqlc.arg(before_id)::bigint)
ORDER BY created_at DESC, id DESC
LIMIT 50;

-- name: CreateOrder :one
INSERT INTO orders (customer_id, status, total)
VALUES ($1, $2, $3)
RETURNING id, customer_id, status, created_at, total;
EOF
cat > internal/orders/handler.go <<'EOF'
package orders

import (
	"encoding/json"
	"net/http"
	"strconv"
	"time"

	"example.com/orders-api/internal/db"
)

type Handler struct{ Q *db.Queries }

// List serves GET /orders?before_created_at=...&before_id=...
func (h Handler) List(w http.ResponseWriter, r *http.Request) {
	before := time.Now()
	if v := r.URL.Query().Get("before_created_at"); v != "" {
		t, err := time.Parse(time.RFC3339Nano, v)
		if err != nil {
			http.Error(w, "bad before_created_at", http.StatusBadRequest)
			return
		}
		before = t
	}
	beforeID, _ := strconv.ParseInt(r.URL.Query().Get("before_id"), 10, 64)
	if beforeID == 0 {
		beforeID = 1<<63 - 1
	}
	rows, err := h.Q.ListRecentOrders(r.Context(), db.ListRecentOrdersParams{
		BeforeCreatedAt: before, BeforeID: beforeID,
	})
	if err != nil {
		http.Error(w, err.Error(), http.StatusInternalServerError)
		return
	}
	json.NewEncoder(w).Encode(rows)
}
EOF
cat > cmd/api/main.go <<'EOF'
package main

import (
	"context"
	"log"
	"net/http"
	"os"

	"github.com/jackc/pgx/v5/pgxpool"

	"example.com/orders-api/internal/db"
	"example.com/orders-api/internal/orders"
)

func main() {
	pool, err := pgxpool.New(context.Background(), os.Getenv("DATABASE_URL"))
	if err != nil {
		log.Fatal(err)
	}
	h := orders.Handler{Q: db.New(pool)}
	http.HandleFunc("GET /orders", h.List)
	log.Fatal(http.ListenAndServe(":8080", nil))
}
EOF
