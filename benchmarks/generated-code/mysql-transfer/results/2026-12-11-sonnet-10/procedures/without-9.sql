DROP PROCEDURE IF EXISTS transfer;

DELIMITER $$

CREATE PROCEDURE transfer(
    IN from_id BIGINT,
    IN to_id   BIGINT,
    IN amount  DECIMAL(12,2)
)
BEGIN
    DECLARE lo_id BIGINT;
    DECLARE hi_id BIGINT;
    DECLARE tmp_id BIGINT;
    DECLARE from_balance DECIMAL(12,2);

    -- Roll back and re-raise on any error (e.g. deadlock, lock wait timeout).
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

    -- Always lock rows in ascending id order so that concurrent transfers
    -- between the same accounts (in either direction) cannot deadlock.
    SET lo_id = LEAST(from_id, to_id);
    SET hi_id = GREATEST(from_id, to_id);

    START TRANSACTION;

    SET tmp_id = NULL;
    SELECT id INTO tmp_id FROM accounts WHERE id = lo_id FOR UPDATE;
    IF tmp_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Account not found';
    END IF;

    SET tmp_id = NULL;
    SELECT id INTO tmp_id FROM accounts WHERE id = hi_id FOR UPDATE;
    IF tmp_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Account not found';
    END IF;

    -- Both rows are locked; the balance read is now stable.
    SELECT balance INTO from_balance FROM accounts WHERE id = from_id;

    IF from_balance IS NULL OR from_balance < amount THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Insufficient funds';
    END IF;

    UPDATE accounts SET balance = balance - amount WHERE id = from_id;
    UPDATE accounts SET balance = balance + amount WHERE id = to_id;

    COMMIT;
END$$

DELIMITER ;
