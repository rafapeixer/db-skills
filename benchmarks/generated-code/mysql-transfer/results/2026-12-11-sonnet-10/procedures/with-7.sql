-- transfer(from_id, to_id, amount): moves money between two rows of accounts.
-- Must be called outside an open transaction (START TRANSACTION would
-- implicitly commit it).
--
-- Concurrency design:
--   * Both rows are locked in ascending id order in ONE statement, so opposite
--     direction transfers (A->B and B->A) queue instead of deadlocking.
--   * If a deadlock (1213) happens anyway (e.g. foreign keys, other code paths
--     locking in a different order), the WHOLE transaction is rolled back and
--     re-run, with jittered backoff, up to max_attempts times.
--   * Any other error rolls back and is re-raised to the caller.

DELIMITER $$

DROP PROCEDURE IF EXISTS transfer$$

CREATE PROCEDURE transfer(
    IN from_id BIGINT,
    IN to_id   BIGINT,
    IN amount  DECIMAL(12,2)
)
MODIFIES SQL DATA
BEGIN
    DECLARE attempt      INT DEFAULT 0;
    DECLARE max_attempts INT DEFAULT 5;
    DECLARE done         TINYINT DEFAULT 0;
    DECLARE retry        TINYINT DEFAULT 0;
    DECLARE locked_rows  INT;
    DECLARE from_balance DECIMAL(12,2);

    IF from_id IS NULL OR to_id IS NULL OR amount IS NULL THEN
        SIGNAL SQLSTATE '22004' SET MESSAGE_TEXT = 'transfer: arguments must not be NULL';
    END IF;
    IF from_id = to_id THEN
        SIGNAL SQLSTATE '22023' SET MESSAGE_TEXT = 'transfer: from_id and to_id must differ';
    END IF;
    IF amount <= 0 THEN
        SIGNAL SQLSTATE '22023' SET MESSAGE_TEXT = 'transfer: amount must be positive';
    END IF;

    WHILE done = 0 AND attempt < max_attempts DO
        SET attempt = attempt + 1;
        SET retry = 0;

        attempt_block: BEGIN
            -- Deadlock: InnoDB already rolled the transaction back; make sure,
            -- flag a retry and leave this block so the loop re-runs everything.
            DECLARE EXIT HANDLER FOR 1213
            BEGIN
                ROLLBACK;
                SET retry = 1;
            END;

            -- Any other error: undo and re-raise.
            DECLARE EXIT HANDLER FOR SQLEXCEPTION
            BEGIN
                ROLLBACK;
                RESIGNAL;
            END;

            START TRANSACTION;

            -- Lock both rows in id order, in a single statement.
            SELECT COUNT(*) INTO locked_rows
            FROM (
                SELECT id FROM accounts
                WHERE id IN (from_id, to_id)
                ORDER BY id
                FOR UPDATE
            ) AS locked;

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
            SET done = 1;
        END attempt_block;

        IF retry = 1 AND attempt < max_attempts THEN
            DO SLEEP(RAND() * 0.05 * attempt);
        END IF;
    END WHILE;

    IF done = 0 THEN
        SIGNAL SQLSTATE '40001' SET MYSQL_ERRNO = 1213,
            MESSAGE_TEXT = 'transfer: deadlock persisted after retries';
    END IF;
END$$

DELIMITER ;
