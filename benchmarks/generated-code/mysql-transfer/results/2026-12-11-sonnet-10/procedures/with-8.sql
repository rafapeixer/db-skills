-- transfer(from_id, to_id, amount): moves money between two rows of
-- accounts(id BIGINT PRIMARY KEY, balance DECIMAL(12,2)).
--
-- Concurrency: both rows are locked with one ORDER BY id FOR UPDATE, so A->B and
-- B->A transfers always lock in the same order and queue instead of deadlocking.
-- As a safety net, the whole transaction is retried (bounded) on error 1213.
--
-- Call it with no transaction open: START TRANSACTION would implicitly commit
-- an outer one, and a retry only makes sense if this procedure owns the transaction.

DROP PROCEDURE IF EXISTS transfer;

DELIMITER $$

CREATE PROCEDURE transfer(IN p_from_id BIGINT, IN p_to_id BIGINT, IN p_amount DECIMAL(12,2))
BEGIN
    DECLARE v_attempt   INT DEFAULT 0;
    DECLARE v_max       INT DEFAULT 5;
    DECLARE v_done      TINYINT DEFAULT 0;
    DECLARE v_locked    INT;
    DECLARE v_balance   DECIMAL(12,2);

    IF p_from_id IS NULL OR p_to_id IS NULL OR p_amount IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: arguments must not be NULL';
    END IF;
    IF p_amount <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: amount must be positive';
    END IF;
    IF p_from_id = p_to_id THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: from_id and to_id must differ';
    END IF;

    retry_loop: WHILE v_done = 0 DO
        SET v_attempt = v_attempt + 1;

        attempt: BEGIN
            -- Deadlock (1213): the transaction is already rolled back by InnoDB.
            -- Leave this block and run the whole transaction again.
            DECLARE EXIT HANDLER FOR 1213
            BEGIN
                ROLLBACK;
                IF v_attempt >= v_max THEN
                    RESIGNAL;
                END IF;
                DO SLEEP(0.01 * v_attempt * (1 + RAND()));
            END;

            -- Any other error (including 1205): undo everything, then re-raise.
            DECLARE EXIT HANDLER FOR SQLEXCEPTION
            BEGIN
                ROLLBACK;
                RESIGNAL;
            END;

            START TRANSACTION;

            -- Lock both rows in id order, whatever the transfer direction.
            SELECT COUNT(*) INTO v_locked
              FROM (SELECT id FROM accounts
                     WHERE id IN (p_from_id, p_to_id)
                     ORDER BY id
                       FOR UPDATE) AS locked_rows;

            IF v_locked <> 2 THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: account not found';
            END IF;

            SELECT balance INTO v_balance FROM accounts WHERE id = p_from_id;

            IF v_balance < p_amount THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: insufficient funds';
            END IF;

            UPDATE accounts SET balance = balance - p_amount WHERE id = p_from_id;
            UPDATE accounts SET balance = balance + p_amount WHERE id = p_to_id;

            COMMIT;
            SET v_done = 1;
        END attempt;
    END WHILE retry_loop;
END$$

DELIMITER ;
