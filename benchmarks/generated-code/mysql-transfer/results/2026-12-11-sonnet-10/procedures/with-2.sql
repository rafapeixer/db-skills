-- transfer(from_id, to_id, amount): moves money between two accounts.
--
-- Concurrency design:
--   * Both rows are locked in ascending id order, whatever the direction of the
--     transfer, so opposite transfers between the same accounts queue instead
--     of deadlocking.
--   * If InnoDB still picks the transaction as a deadlock victim (1213), the
--     WHOLE transaction is rolled back and re-run (bounded, with backoff).
--   * Any other error rolls back and is re-raised to the caller.
--
-- Call it with no transaction open: START TRANSACTION would implicitly commit
-- an outer one, and a retry could not re-run the caller's earlier statements.

DROP PROCEDURE IF EXISTS transfer;

DELIMITER $$

CREATE PROCEDURE transfer(
    IN from_id BIGINT,
    IN to_id   BIGINT,
    IN amount  DECIMAL(12,2)
)
BEGIN
    DECLARE v_attempt    INT DEFAULT 0;
    DECLARE v_max        INT DEFAULT 5;
    DECLARE v_done       BOOLEAN DEFAULT FALSE;
    DECLARE v_deadlocked BOOLEAN;
    DECLARE v_lo         BIGINT;
    DECLARE v_hi         BIGINT;
    DECLARE v_id         BIGINT;
    DECLARE v_count      INT;
    DECLARE v_balance    DECIMAL(12,2);

    IF from_id IS NULL OR to_id IS NULL OR amount IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: arguments must not be NULL';
    END IF;
    IF amount <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: amount must be positive';
    END IF;
    IF from_id = to_id THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: from_id and to_id must differ';
    END IF;

    SET v_lo = LEAST(from_id, to_id);
    SET v_hi = GREATEST(from_id, to_id);

    retry: WHILE NOT v_done DO
        SET v_attempt = v_attempt + 1;
        SET v_deadlocked = FALSE;

        attempt: BEGIN
            -- Deadlock victim: the whole transaction is already undone; retry it.
            DECLARE EXIT HANDLER FOR 1213
            BEGIN
                ROLLBACK;
                SET v_deadlocked = TRUE;
            END;

            -- Anything else (incl. 1205 lock wait timeout): undo everything, re-raise.
            DECLARE EXIT HANDLER FOR SQLEXCEPTION
            BEGIN
                ROLLBACK;
                RESIGNAL;
            END;

            START TRANSACTION;

            -- Lock in ascending id order.
            SELECT id INTO v_id FROM accounts WHERE id = v_lo FOR UPDATE;
            SELECT id INTO v_id FROM accounts WHERE id = v_hi FOR UPDATE;

            SELECT COUNT(*) INTO v_count FROM accounts WHERE id IN (from_id, to_id);
            IF v_count <> 2 THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: account not found';
            END IF;

            -- Read after locking, so the value cannot change underneath us.
            SELECT balance INTO v_balance FROM accounts WHERE id = from_id;
            IF v_balance < amount THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: insufficient funds';
            END IF;

            UPDATE accounts SET balance = balance - amount WHERE id = from_id;
            UPDATE accounts SET balance = balance + amount WHERE id = to_id;

            COMMIT;
            SET v_done = TRUE;
        END attempt;

        IF v_deadlocked THEN
            IF v_attempt >= v_max THEN
                SIGNAL SQLSTATE '40001'
                    SET MESSAGE_TEXT = 'transfer: deadlock persisted after retries',
                        MYSQL_ERRNO = 1213;
            END IF;
            -- Jittered backoff before re-running the whole transaction.
            DO SLEEP(RAND() * 0.05 * v_attempt);
        END IF;
    END WHILE retry;
END$$

DELIMITER ;
