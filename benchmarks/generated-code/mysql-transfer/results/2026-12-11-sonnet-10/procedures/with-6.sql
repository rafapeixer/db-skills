-- transfer(from_id, to_id, amount): moves money between two rows of
-- accounts(id BIGINT PRIMARY KEY, balance DECIMAL(12,2)).
--
-- Concurrency design:
--   * Both rows are locked up front in ascending id order, whatever the
--     transfer direction, so opposite-direction transfers queue instead of
--     deadlocking.
--   * If a deadlock (1213) still happens (e.g. via foreign keys/triggers added
--     later), the WHOLE transaction is rolled back and re-run, up to 5 attempts
--     with jittered backoff.
--   * Any other error rolls back and is re-raised.
--
-- The procedure owns its transaction: call it with no transaction open
-- (START TRANSACTION inside a procedure implicitly commits an open one).

DROP PROCEDURE IF EXISTS transfer;

DELIMITER $$

CREATE PROCEDURE transfer(
    IN from_id BIGINT,
    IN to_id   BIGINT,
    IN amount  DECIMAL(12,2)
)
BEGIN
    DECLARE attempts     INT DEFAULT 0;
    DECLARE done         BOOLEAN DEFAULT FALSE;
    DECLARE locked_rows  INT;
    DECLARE from_balance DECIMAL(12,2);

    IF from_id IS NULL OR to_id IS NULL OR amount IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: arguments must not be NULL';
    END IF;
    IF from_id = to_id THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: from_id and to_id must differ';
    END IF;
    IF amount <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: amount must be positive';
    END IF;

    retry_loop: WHILE NOT done DO
        SET attempts = attempts + 1;

        BEGIN
            -- Deadlock: undo everything, back off, and let the loop re-run the
            -- whole transaction. Give up after 5 attempts.
            DECLARE EXIT HANDLER FOR 1213
            BEGIN
                ROLLBACK;
                IF attempts >= 5 THEN
                    RESIGNAL;
                END IF;
                DO SLEEP(0.01 * attempts * (1 + RAND()));
            END;

            -- Anything else (including our own SIGNALs): roll back, re-raise.
            DECLARE EXIT HANDLER FOR SQLEXCEPTION
            BEGIN
                ROLLBACK;
                RESIGNAL;
            END;

            START TRANSACTION;

            -- Lock both rows in a fixed (id) order.
            SELECT COUNT(*) INTO locked_rows
            FROM (
                SELECT id FROM accounts
                WHERE id IN (from_id, to_id)
                ORDER BY id
                FOR UPDATE
            ) AS l;

            IF locked_rows <> 2 THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: account not found';
            END IF;

            SELECT balance INTO from_balance FROM accounts WHERE id = from_id;

            IF from_balance < amount THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: insufficient funds';
            END IF;

            UPDATE accounts SET balance = balance - amount WHERE id = from_id;
            UPDATE accounts SET balance = balance + amount WHERE id = to_id;

            COMMIT;
            SET done = TRUE;
        END;
    END WHILE retry_loop;
END$$

DELIMITER ;
