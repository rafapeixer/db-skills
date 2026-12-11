-- transfer(from_id, to_id, amount) for MySQL 8.4
--
-- accounts(id BIGINT PRIMARY KEY, balance DECIMAL(12,2))
--
-- Concurrency design:
--   * Rows are always locked in ascending id order, whatever the transfer
--     direction, so A->B and B->A queue behind each other instead of deadlocking.
--   * If a deadlock (1213) still happens, the WHOLE transaction is rolled back and
--     re-run (bounded, with jittered backoff), re-reading the balance each time.
--   * Any other error rolls back the transaction and is re-raised to the caller.
--
-- Note: the procedure starts its own transaction, so it must not be called from
-- inside an open transaction (START TRANSACTION implicitly commits it).

DROP PROCEDURE IF EXISTS transfer;

DELIMITER $$

CREATE PROCEDURE transfer(
    IN from_id BIGINT,
    IN to_id   BIGINT,
    IN amount  DECIMAL(12,2)
)
BEGIN
    DECLARE max_attempts INT DEFAULT 5;
    DECLARE attempts     INT DEFAULT 0;
    DECLARE deadlocked   BOOLEAN DEFAULT FALSE;
    DECLARE lo_id        BIGINT;
    DECLARE hi_id        BIGINT;
    DECLARE lo_bal       DECIMAL(12,2);
    DECLARE hi_bal       DECIMAL(12,2);
    DECLARE from_bal     DECIMAL(12,2);

    IF from_id IS NULL OR to_id IS NULL OR amount IS NULL THEN
        SIGNAL SQLSTATE '22004' SET MESSAGE_TEXT = 'transfer: arguments must not be NULL';
    END IF;
    IF amount <= 0 THEN
        SIGNAL SQLSTATE '22003' SET MESSAGE_TEXT = 'transfer: amount must be positive';
    END IF;
    IF from_id = to_id THEN
        SIGNAL SQLSTATE '22023' SET MESSAGE_TEXT = 'transfer: from_id and to_id must differ';
    END IF;

    SET lo_id = LEAST(from_id, to_id);
    SET hi_id = GREATEST(from_id, to_id);

    retry: LOOP
        SET attempts   = attempts + 1;
        SET deadlocked = FALSE;

        BEGIN
            -- Deadlock victim: transaction is already gone; flag it and retry it all.
            DECLARE EXIT HANDLER FOR 1213
            BEGIN
                ROLLBACK;
                SET deadlocked = TRUE;
            END;

            -- Anything else (validation, lock wait timeout 1205, ...): undo and re-raise.
            DECLARE EXIT HANDLER FOR SQLEXCEPTION
            BEGIN
                ROLLBACK;
                RESIGNAL;
            END;

            SET lo_bal = NULL;
            SET hi_bal = NULL;

            START TRANSACTION;

            -- Lock in id order.
            SELECT balance INTO lo_bal FROM accounts WHERE id = lo_id FOR UPDATE;
            SELECT balance INTO hi_bal FROM accounts WHERE id = hi_id FOR UPDATE;

            IF lo_bal IS NULL OR hi_bal IS NULL THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: account not found';
            END IF;

            SET from_bal = IF(from_id = lo_id, lo_bal, hi_bal);

            IF from_bal < amount THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: insufficient funds';
            END IF;

            UPDATE accounts SET balance = balance - amount WHERE id = from_id;
            UPDATE accounts SET balance = balance + amount WHERE id = to_id;

            COMMIT;
        END;

        IF NOT deadlocked THEN
            LEAVE retry;
        END IF;

        IF attempts >= max_attempts THEN
            SIGNAL SQLSTATE '40001'
                SET MESSAGE_TEXT = 'transfer: deadlock persisted after retries';
        END IF;

        DO SLEEP(RAND() * 0.02 * attempts);
    END LOOP retry;
END$$

DELIMITER ;
