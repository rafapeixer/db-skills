-- transfer(from_id, to_id, amount) for accounts(id BIGINT PRIMARY KEY, balance DECIMAL(12,2)).
--
-- Concurrency design:
--   * Rows are locked in ascending id order regardless of transfer direction,
--     so opposite-direction transfers queue instead of deadlocking.
--   * The procedure owns its transaction (call it with no transaction open;
--     START TRANSACTION would implicitly commit an outer one).
--   * As a safety net, a deadlock (1213) rolls back the whole transaction and
--     reruns it from the start, up to 5 attempts with a short jittered backoff.
--   * Any other error rolls back and is re-raised to the caller (including
--     1205 lock wait timeout, so the caller never commits a half transaction).

DROP PROCEDURE IF EXISTS transfer;

DELIMITER $$

CREATE PROCEDURE transfer(
    IN from_id BIGINT,
    IN to_id   BIGINT,
    IN amount  DECIMAL(12,2)
)
BEGIN
    DECLARE attempts   INT     DEFAULT 0;
    DECLARE done       TINYINT DEFAULT 0;
    DECLARE deadlocked TINYINT DEFAULT 0;
    DECLARE lo_id      BIGINT;
    DECLARE hi_id      BIGINT;
    DECLARE lo_bal     DECIMAL(12,2);
    DECLARE hi_bal     DECIMAL(12,2);
    DECLARE from_bal   DECIMAL(12,2);

    IF from_id IS NULL OR to_id IS NULL OR amount IS NULL OR amount <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: invalid arguments';
    END IF;
    IF from_id = to_id THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: from_id and to_id must differ';
    END IF;

    SET lo_id = LEAST(from_id, to_id);
    SET hi_id = GREATEST(from_id, to_id);

    retry: WHILE done = 0 DO
        SET attempts = attempts + 1;
        SET deadlocked = 0;

        BEGIN
            DECLARE EXIT HANDLER FOR 1213
            BEGIN
                ROLLBACK;
                SET deadlocked = 1;
            END;

            DECLARE EXIT HANDLER FOR SQLEXCEPTION
            BEGIN
                ROLLBACK;
                RESIGNAL;
            END;

            SET lo_bal = NULL, hi_bal = NULL;

            START TRANSACTION;

            -- Lock in id order, always.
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
            SET done = 1;
        END;

        IF deadlocked = 1 THEN
            IF attempts >= 5 THEN
                SIGNAL SQLSTATE '40001' SET MYSQL_ERRNO = 1213,
                    MESSAGE_TEXT = 'transfer: deadlock persisted after 5 attempts';
            END IF;
            DO SLEEP(0.01 * attempts * (1 + RAND()));
        END IF;
    END WHILE retry;
END$$

DELIMITER ;
