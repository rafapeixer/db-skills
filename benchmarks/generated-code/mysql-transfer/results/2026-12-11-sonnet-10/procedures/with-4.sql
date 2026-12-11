DROP PROCEDURE IF EXISTS transfer;

DELIMITER $$

CREATE PROCEDURE transfer(
    IN from_id BIGINT,
    IN to_id   BIGINT,
    IN amount  DECIMAL(12,2)
)
BEGIN
    DECLARE v_attempts INT DEFAULT 0;
    DECLARE v_done     BOOLEAN DEFAULT FALSE;

    IF from_id IS NULL OR to_id IS NULL OR amount IS NULL OR amount <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: invalid arguments';
    END IF;
    IF from_id = to_id THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: from_id and to_id must differ';
    END IF;

    -- Retry the WHOLE transaction on deadlock (1213), bounded.
    retry_loop: WHILE NOT v_done DO
        BEGIN
            DECLARE v_rows    INT;
            DECLARE v_balance DECIMAL(12,2);

            -- Deadlock: transaction already rolled back by InnoDB; roll back
            -- explicitly, then loop again unless attempts are exhausted.
            DECLARE EXIT HANDLER FOR 1213
            BEGIN
                ROLLBACK;
                SET v_attempts = v_attempts + 1;
                IF v_attempts >= 5 THEN
                    RESIGNAL;
                END IF;
                DO SLEEP(0.01 * v_attempts * (1 + RAND()));
            END;

            -- Any other error (incl. 1205 lock wait timeout): roll back everything.
            DECLARE EXIT HANDLER FOR SQLEXCEPTION
            BEGIN
                ROLLBACK;
                RESIGNAL;
            END;

            START TRANSACTION;

            -- Lock both rows in ascending id order, regardless of transfer
            -- direction, so opposite-direction transfers queue, not deadlock.
            SELECT COUNT(*) INTO v_rows FROM (
                SELECT id FROM accounts
                WHERE id IN (from_id, to_id)
                ORDER BY id
                FOR UPDATE
            ) AS locked;

            IF v_rows <> 2 THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: account not found';
            END IF;

            SELECT balance INTO v_balance FROM accounts WHERE id = from_id;

            IF v_balance < amount THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: insufficient funds';
            END IF;

            UPDATE accounts SET balance = balance - amount WHERE id = from_id;
            UPDATE accounts SET balance = balance + amount WHERE id = to_id;

            COMMIT;
            SET v_done = TRUE;
        END;
    END WHILE retry_loop;
END$$

DELIMITER ;
