-- transfer(from_id, to_id, amount) for accounts(id BIGINT PRIMARY KEY, balance DECIMAL(12,2)).
--
-- * Locks both rows in id order, so opposite-direction transfers queue instead of deadlocking.
-- * Runs its own transaction (START TRANSACTION commits any transaction the caller has open).
-- * On deadlock (1213) rolls back and retries the whole transaction, bounded, with jittered backoff.
-- * Any other error (including 1205 lock wait timeout) rolls back and is re-raised.

DROP PROCEDURE IF EXISTS transfer;

DELIMITER $$

CREATE PROCEDURE transfer(IN from_id BIGINT, IN to_id BIGINT, IN amount DECIMAL(12,2))
BEGIN
  DECLARE attempts     INT DEFAULT 0;
  DECLARE max_attempts INT DEFAULT 5;
  DECLARE deadlocked   TINYINT(1) DEFAULT 0;
  DECLARE found_rows   INT DEFAULT 0;
  DECLARE from_balance DECIMAL(12,2);

  IF from_id IS NULL OR to_id IS NULL OR amount IS NULL OR amount <= 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: invalid arguments';
  END IF;
  IF from_id = to_id THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: from_id and to_id must differ';
  END IF;

  retry: LOOP
    SET deadlocked = 0;

    BEGIN
      DECLARE EXIT HANDLER FOR 1213
      BEGIN
        ROLLBACK;
        SET deadlocked = 1;
      END;

      DECLARE EXIT HANDLER FOR SQLEXCEPTION
      BEGIN
        ROLLBACK;
        RESIGNAL;
      END;

      START TRANSACTION;

      -- Lock both rows in a consistent order (ascending id), whatever the direction.
      SELECT COUNT(*) INTO found_rows
        FROM (SELECT id FROM accounts
               WHERE id IN (from_id, to_id)
               ORDER BY id
                 FOR UPDATE) AS locked;

      IF found_rows <> 2 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: account not found';
      END IF;

      SELECT balance INTO from_balance FROM accounts WHERE id = from_id FOR UPDATE;

      IF from_balance < amount THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'transfer: insufficient funds';
      END IF;

      UPDATE accounts SET balance = balance - amount WHERE id = from_id;
      UPDATE accounts SET balance = balance + amount WHERE id = to_id;

      COMMIT;
    END;

    IF deadlocked = 0 THEN
      LEAVE retry;
    END IF;

    SET attempts = attempts + 1;
    IF attempts >= max_attempts THEN
      SIGNAL SQLSTATE '40001' SET MESSAGE_TEXT = 'transfer: deadlock, retries exhausted';
    END IF;

    DO SLEEP(RAND() * 0.02 * attempts);
  END LOOP retry;
END$$

DELIMITER ;
