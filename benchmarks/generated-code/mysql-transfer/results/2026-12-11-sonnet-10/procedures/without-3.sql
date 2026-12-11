DROP PROCEDURE IF EXISTS transfer;

DELIMITER $$

CREATE PROCEDURE transfer(
    IN from_id BIGINT,
    IN to_id   BIGINT,
    IN amount  DECIMAL(12,2)
)
MODIFIES SQL DATA
BEGIN
    DECLARE lo_id, hi_id BIGINT;
    DECLARE from_balance DECIMAL(12,2);
    DECLARE found_rows_cnt INT;

    -- Any error: undo everything and re-raise to the caller.
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF from_id IS NULL OR to_id IS NULL OR amount IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: arguments must not be NULL';
    END IF;
    IF amount <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: amount must be positive';
    END IF;
    IF from_id = to_id THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: source and destination must differ';
    END IF;

    -- Always lock rows in ascending id order so opposite-direction
    -- transfers between the same accounts cannot deadlock.
    SET lo_id = LEAST(from_id, to_id);
    SET hi_id = GREATEST(from_id, to_id);

    START TRANSACTION;

    SELECT COUNT(*) INTO found_rows_cnt
      FROM (SELECT id FROM accounts WHERE id = lo_id FOR UPDATE) AS l;
    IF found_rows_cnt = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: account not found';
    END IF;

    SELECT COUNT(*) INTO found_rows_cnt
      FROM (SELECT id FROM accounts WHERE id = hi_id FOR UPDATE) AS h;
    IF found_rows_cnt = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: account not found';
    END IF;

    -- Both rows are locked; the balance read is now stable.
    SELECT balance INTO from_balance FROM accounts WHERE id = from_id;
    IF from_balance < amount THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: insufficient funds';
    END IF;

    UPDATE accounts SET balance = balance - amount WHERE id = from_id;
    UPDATE accounts SET balance = balance + amount WHERE id = to_id;

    COMMIT;
END$$

DELIMITER ;
