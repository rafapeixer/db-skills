DROP PROCEDURE IF EXISTS transfer;

DELIMITER $$

CREATE PROCEDURE transfer(IN from_id BIGINT, IN to_id BIGINT, IN amount DECIMAL(12,2))
BEGIN
    DECLARE v_from_balance DECIMAL(12,2) DEFAULT NULL;
    DECLARE v_to_balance   DECIMAL(12,2) DEFAULT NULL;

    -- Any error: roll back and re-raise to the caller.
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF from_id IS NULL OR to_id IS NULL OR amount IS NULL OR amount <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid transfer arguments';
    END IF;

    IF from_id = to_id THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Cannot transfer to the same account';
    END IF;

    START TRANSACTION;

    -- Always lock rows in ascending id order so opposite-direction transfers
    -- between the same accounts cannot deadlock.
    IF from_id < to_id THEN
        SELECT balance INTO v_from_balance FROM accounts WHERE id = from_id FOR UPDATE;
        SELECT balance INTO v_to_balance   FROM accounts WHERE id = to_id   FOR UPDATE;
    ELSE
        SELECT balance INTO v_to_balance   FROM accounts WHERE id = to_id   FOR UPDATE;
        SELECT balance INTO v_from_balance FROM accounts WHERE id = from_id FOR UPDATE;
    END IF;

    IF v_from_balance IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Source account not found';
    END IF;

    IF v_to_balance IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Destination account not found';
    END IF;

    IF v_from_balance < amount THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Insufficient funds';
    END IF;

    UPDATE accounts SET balance = balance - amount WHERE id = from_id;
    UPDATE accounts SET balance = balance + amount WHERE id = to_id;

    COMMIT;
END$$

DELIMITER ;
