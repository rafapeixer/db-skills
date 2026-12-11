DROP PROCEDURE IF EXISTS transfer;

DELIMITER $$

CREATE PROCEDURE transfer(
    IN from_id BIGINT,
    IN to_id   BIGINT,
    IN amount  DECIMAL(12,2)
)
BEGIN
    DECLARE v_balance DECIMAL(12,2);
    DECLARE v_found   INT DEFAULT 0;
    DECLARE v_first   BIGINT;
    DECLARE v_second  BIGINT;

    -- Any error (incl. deadlock 1213 / lock timeout 1205): roll back and re-raise.
    -- Callers should retry on 1213/1205.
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

    -- Consistent lock order (lowest id first) prevents deadlocks
    SET v_first  = LEAST(from_id, to_id);
    SET v_second = GREATEST(from_id, to_id);

    START TRANSACTION;

    SELECT COUNT(*) INTO v_found
      FROM (SELECT id FROM accounts WHERE id = v_first FOR UPDATE) t;
    IF v_found = 0 THEN
        ROLLBACK;
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Account not found';
    END IF;

    SELECT COUNT(*) INTO v_found
      FROM (SELECT id FROM accounts WHERE id = v_second FOR UPDATE) t;
    IF v_found = 0 THEN
        ROLLBACK;
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Account not found';
    END IF;

    SELECT balance INTO v_balance FROM accounts WHERE id = from_id;

    IF v_balance < amount THEN
        ROLLBACK;
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Insufficient funds';
    END IF;

    UPDATE accounts SET balance = balance - amount WHERE id = from_id;
    UPDATE accounts SET balance = balance + amount WHERE id = to_id;

    COMMIT;
END$$

DELIMITER ;
