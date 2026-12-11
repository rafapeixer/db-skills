DROP PROCEDURE IF EXISTS transfer;

DELIMITER $$

CREATE PROCEDURE transfer(IN from_id BIGINT, IN to_id BIGINT, IN amount DECIMAL(12,2))
BEGIN
  DECLARE v_attempt   INT DEFAULT 0;
  DECLARE v_deadlock  TINYINT DEFAULT 0;
  DECLARE v_first     BIGINT;
  DECLARE v_second    BIGINT;
  DECLARE v_from_bal  DECIMAL(12,2);
  DECLARE v_to_bal    DECIMAL(12,2);

  IF from_id IS NULL OR to_id IS NULL OR amount IS NULL OR amount <= 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'invalid arguments: amount must be > 0';
  END IF;
  IF from_id = to_id THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'from_id and to_id must differ';
  END IF;

  -- Always lock the lower id first so opposite-direction transfers queue
  -- instead of deadlocking.
  SET v_first  = LEAST(from_id, to_id);
  SET v_second = GREATEST(from_id, to_id);

  retry: LOOP
    SET v_attempt = v_attempt + 1;
    SET v_deadlock = 0;

    BEGIN
      -- Deadlock (1213): the whole transaction was rolled back; retry all of it.
      DECLARE EXIT HANDLER FOR 1213
      BEGIN
        ROLLBACK;
        SET v_deadlock = 1;
      END;
      -- Anything else (incl. 1205 lock wait timeout): roll back everything, re-raise.
      DECLARE EXIT HANDLER FOR SQLEXCEPTION
      BEGIN
        ROLLBACK;
        RESIGNAL;
      END;

      START TRANSACTION;

      SET v_from_bal = NULL, v_to_bal = NULL;
      SELECT balance INTO v_from_bal FROM accounts WHERE id = v_first FOR UPDATE;
      SELECT balance INTO v_to_bal   FROM accounts WHERE id = v_second FOR UPDATE;
      -- NULL here means the row does not exist (balance is only NULL if the column allows it).

      IF v_from_bal IS NULL OR v_to_bal IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'account not found';
      END IF;

      -- Rows are locked by us now, so this read is stable.
      SELECT balance INTO v_from_bal FROM accounts WHERE id = from_id;
      IF v_from_bal < amount THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'insufficient funds';
      END IF;

      UPDATE accounts SET balance = balance - amount WHERE id = from_id;
      UPDATE accounts SET balance = balance + amount WHERE id = to_id;

      COMMIT;
    END;

    IF v_deadlock = 0 THEN
      LEAVE retry;
    END IF;
    IF v_attempt >= 5 THEN
      SIGNAL SQLSTATE '40001' SET MESSAGE_TEXT = 'transfer: deadlock retries exhausted',
        MYSQL_ERRNO = 1213;
    END IF;
    DO SLEEP(RAND() * 0.05 * v_attempt);
  END LOOP retry;
END$$

DELIMITER ;
