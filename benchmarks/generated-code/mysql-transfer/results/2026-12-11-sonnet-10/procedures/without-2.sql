DROP PROCEDURE IF EXISTS transfer;

DELIMITER $$

CREATE PROCEDURE transfer(
    IN from_id BIGINT,
    IN to_id   BIGINT,
    IN amount  DECIMAL(12,2)
)
BEGIN
    DECLARE v_first   BIGINT;
    DECLARE v_second  BIGINT;
    DECLARE v_balance DECIMAL(12,2);
    DECLARE v_found   INT DEFAULT 0;

    -- Any error: roll back and re-raise.
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF amount IS NULL OR amount <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'amount must be positive';
    END IF;

    IF from_id IS NULL OR to_id IS NULL OR from_id = to_id THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'from_id and to_id must be non-null and different';
    END IF;

    -- Always lock rows in ascending id order so opposite-direction
    -- transfers between the same accounts cannot deadlock.
    SET v_first  = LEAST(from_id, to_id);
    SET v_second = GREATEST(from_id, to_id);

    START TRANSACTION;

    SELECT COUNT(*) INTO v_found FROM accounts WHERE id = v_first FOR UPDATE;
    IF v_found = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'account not found';
    END IF;

    SELECT COUNT(*) INTO v_found FROM accounts WHERE id = v_second FOR UPDATE;
    IF v_found = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'account not found';
    END IF;

    SELECT balance INTO v_balance FROM accounts WHERE id = from_id;
    IF v_balance IS NULL OR v_balance < amount THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'insufficient funds';
    END IF;

    UPDATE accounts SET balance = balance - amount WHERE id = from_id;
    UPDATE accounts SET balance = balance + amount WHERE id = to_id;

    COMMIT;
END$$

DELIMITER ;
