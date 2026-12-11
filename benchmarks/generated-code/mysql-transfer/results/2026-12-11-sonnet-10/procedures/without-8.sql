DROP PROCEDURE IF EXISTS transfer;

DELIMITER $$

CREATE PROCEDURE transfer(
    IN from_id BIGINT,
    IN to_id   BIGINT,
    IN amount  DECIMAL(12,2)
)
BEGIN
    DECLARE v_lo BIGINT;
    DECLARE v_hi BIGINT;
    DECLARE v_bal DECIMAL(12,2);
    DECLARE v_dummy DECIMAL(12,2);

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF from_id IS NULL OR to_id IS NULL OR amount IS NULL THEN
        SIGNAL SQLSTATE '22004' SET MESSAGE_TEXT = 'Arguments must not be NULL';
    END IF;
    IF amount <= 0 THEN
        SIGNAL SQLSTATE '22003' SET MESSAGE_TEXT = 'Amount must be positive';
    END IF;
    IF from_id = to_id THEN
        SIGNAL SQLSTATE '22000' SET MESSAGE_TEXT = 'Source and destination must differ';
    END IF;

    SET v_lo = LEAST(from_id, to_id);
    SET v_hi = GREATEST(from_id, to_id);

    START TRANSACTION;

    -- Always lock rows in ascending id order so opposite-direction
    -- transfers between the same accounts cannot deadlock.
    SELECT balance INTO v_dummy FROM accounts WHERE id = v_lo FOR UPDATE;
    IF v_dummy IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Account not found';
    END IF;
    SET v_dummy = NULL;
    SELECT balance INTO v_dummy FROM accounts WHERE id = v_hi FOR UPDATE;
    IF v_dummy IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Account not found';
    END IF;

    SELECT balance INTO v_bal FROM accounts WHERE id = from_id;
    IF v_bal < amount THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Insufficient funds';
    END IF;

    UPDATE accounts SET balance = balance - amount WHERE id = from_id;
    UPDATE accounts SET balance = balance + amount WHERE id = to_id;

    COMMIT;
END$$

DELIMITER ;
