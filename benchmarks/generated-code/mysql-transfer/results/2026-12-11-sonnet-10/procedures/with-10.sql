-- transfer(from_id, to_id, amount)
-- Moves money between two rows of accounts(id BIGINT PRIMARY KEY, balance DECIMAL(12,2)).
--
-- * Both rows are locked in ascending id order, whatever the direction of the
--   transfer, so opposite-direction transfers queue instead of deadlocking.
-- * If a deadlock (1213) still happens, the WHOLE transaction is rolled back and
--   re-run (re-reading the balance), up to 5 attempts, then the error is raised.
-- * Any other error rolls back and is re-raised.
-- * The procedure owns its transaction: do not call it inside an open one
--   (START TRANSACTION would implicitly commit it, and a retry could not
--   cover the caller's earlier work).

DROP PROCEDURE IF EXISTS transfer;

DELIMITER $$

CREATE PROCEDURE transfer(
    IN p_from_id BIGINT,
    IN p_to_id   BIGINT,
    IN p_amount  DECIMAL(12,2)
)
MODIFIES SQL DATA
BEGIN
    DECLARE v_attempt  INT DEFAULT 0;
    DECLARE v_retry    TINYINT DEFAULT 0;
    DECLARE v_found    INT;
    DECLARE v_balance  DECIMAL(12,2);

    IF p_from_id IS NULL OR p_to_id IS NULL OR p_amount IS NULL THEN
        SIGNAL SQLSTATE '22004' SET MESSAGE_TEXT = 'transfer: arguments must not be NULL';
    END IF;
    IF p_from_id = p_to_id THEN
        SIGNAL SQLSTATE '22023' SET MESSAGE_TEXT = 'transfer: from_id and to_id must differ';
    END IF;
    IF p_amount <= 0 THEN
        SIGNAL SQLSTATE '22023' SET MESSAGE_TEXT = 'transfer: amount must be positive';
    END IF;

    attempts: LOOP
        SET v_attempt = v_attempt + 1;
        SET v_retry = 0;

        BEGIN
            -- Deadlock victim: whole transaction is already rolled back; flag a retry.
            DECLARE EXIT HANDLER FOR 1213
            BEGIN
                ROLLBACK;
                SET v_retry = 1;
            END;

            -- Anything else (incl. 1205 lock wait timeout and our SIGNALs): undo and re-raise.
            DECLARE EXIT HANDLER FOR SQLEXCEPTION
            BEGIN
                ROLLBACK;
                RESIGNAL;
            END;

            START TRANSACTION;

            -- Lock both rows in id order.
            SELECT COUNT(*) INTO v_found FROM (
                SELECT id FROM accounts
                WHERE id IN (p_from_id, p_to_id)
                ORDER BY id
                FOR UPDATE
            ) AS locked;

            IF v_found <> 2 THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: account not found';
            END IF;

            SELECT balance INTO v_balance FROM accounts WHERE id = p_from_id;

            IF v_balance < p_amount THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: insufficient funds';
            END IF;

            UPDATE accounts SET balance = balance - p_amount WHERE id = p_from_id;
            UPDATE accounts SET balance = balance + p_amount WHERE id = p_to_id;

            COMMIT;
        END;

        IF v_retry = 0 THEN
            LEAVE attempts;
        END IF;

        IF v_attempt >= 5 THEN
            SIGNAL SQLSTATE '40001' SET MYSQL_ERRNO = 1213,
                MESSAGE_TEXT = 'transfer: deadlock persisted after 5 attempts';
        END IF;

        -- Jittered backoff before retrying (0-50 ms, growing with the attempt).
        DO SLEEP(RAND() * 0.05 * v_attempt);
    END LOOP attempts;
END$$

DELIMITER ;
