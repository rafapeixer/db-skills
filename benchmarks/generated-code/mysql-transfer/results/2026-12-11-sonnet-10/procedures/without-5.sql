DROP PROCEDURE IF EXISTS transfer;

DELIMITER $$

CREATE PROCEDURE transfer(
    IN from_id BIGINT,
    IN to_id   BIGINT,
    IN amount  DECIMAL(12,2)
)
BEGIN
    DECLARE lo_id, hi_id BIGINT;
    DECLARE from_balance DECIMAL(12,2);
    DECLARE locked_id BIGINT;

    -- Roll back and re-raise on any error (including deadlock/lock timeout).
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF from_id IS NULL OR to_id IS NULL OR amount IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Arguments must not be NULL';
    END IF;
    IF amount <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Amount must be positive';
    END IF;
    IF from_id = to_id THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Cannot transfer to the same account';
    END IF;

    -- Always lock rows in ascending id order so opposite-direction
    -- transfers between the same accounts cannot deadlock.
    SET lo_id = LEAST(from_id, to_id);
    SET hi_id = GREATEST(from_id, to_id);

    START TRANSACTION;

    SET locked_id = NULL;
    SELECT id INTO locked_id FROM accounts WHERE id = lo_id FOR UPDATE;
    IF locked_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Account not found';
    END IF;

    SET locked_id = NULL;
    SELECT id INTO locked_id FROM accounts WHERE id = hi_id FOR UPDATE;
    IF locked_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Account not found';
    END IF;

    -- Both rows are locked; this read is current and stable.
    SELECT balance INTO from_balance FROM accounts WHERE id = from_id;
    IF from_balance < amount THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Insufficient funds';
    END IF;

    UPDATE accounts SET balance = balance - amount WHERE id = from_id;
    UPDATE accounts SET balance = balance + amount WHERE id = to_id;

    COMMIT;
END$$

DELIMITER ;
