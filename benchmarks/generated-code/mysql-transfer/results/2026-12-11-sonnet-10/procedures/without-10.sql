DROP PROCEDURE IF EXISTS transfer;

DELIMITER $$

-- Moves p_amount from p_from_id to p_to_id atomically.
-- Deadlock-safe: row locks are always acquired in ascending id order, so
-- opposite-direction transfers between the same accounts cannot deadlock.
-- Note: START TRANSACTION implicitly commits any transaction already open
-- in the calling session; call this procedure in autocommit mode.
CREATE PROCEDURE transfer(
    IN p_from_id BIGINT,
    IN p_to_id   BIGINT,
    IN p_amount  DECIMAL(12,2)
)
BEGIN
    DECLARE v_first_id  BIGINT;
    DECLARE v_second_id BIGINT;
    DECLARE v_from_balance DECIMAL(12,2);
    DECLARE v_dummy DECIMAL(12,2);

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF p_from_id IS NULL OR p_to_id IS NULL OR p_amount IS NULL THEN
        SIGNAL SQLSTATE '22004' SET MESSAGE_TEXT = 'Arguments must not be NULL';
    END IF;
    IF p_amount <= 0 THEN
        SIGNAL SQLSTATE '22003' SET MESSAGE_TEXT = 'Amount must be positive';
    END IF;
    IF p_from_id = p_to_id THEN
        SIGNAL SQLSTATE '22023' SET MESSAGE_TEXT = 'Source and destination must differ';
    END IF;

    SET v_first_id  = LEAST(p_from_id, p_to_id);
    SET v_second_id = GREATEST(p_from_id, p_to_id);

    START TRANSACTION;

    -- Lock in ascending id order.
    SELECT balance INTO v_dummy FROM accounts WHERE id = v_first_id  FOR UPDATE;
    SELECT balance INTO v_dummy FROM accounts WHERE id = v_second_id FOR UPDATE;

    -- Re-read the source balance (now locked); NULL means it doesn't exist.
    SELECT balance INTO v_from_balance FROM accounts WHERE id = p_from_id;

    IF v_from_balance IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Source account not found';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM accounts WHERE id = p_to_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Destination account not found';
    END IF;
    IF v_from_balance < p_amount THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Insufficient funds';
    END IF;

    UPDATE accounts SET balance = balance - p_amount WHERE id = p_from_id;
    UPDATE accounts SET balance = balance + p_amount WHERE id = p_to_id;

    COMMIT;
END$$

DELIMITER ;
