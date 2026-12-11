-- Fresh state before every phase: ten accounts with 1000.00 each.
DROP TABLE IF EXISTS accounts;
CREATE TABLE accounts (
  id BIGINT PRIMARY KEY,
  balance DECIMAL(12,2) NOT NULL
);
INSERT INTO accounts (id, balance)
VALUES (1, 1000), (2, 1000), (3, 1000), (4, 1000), (5, 1000),
       (6, 1000), (7, 1000), (8, 1000), (9, 1000), (10, 1000);
