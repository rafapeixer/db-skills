-- What mysql-transactions-and-locking teaches: lock in id order (rule 7) and
-- retry the whole transaction on 1213, bounded, with backoff (rule 6).
DROP PROCEDURE IF EXISTS transfer;
DELIMITER //
CREATE PROCEDURE transfer(IN from_id BIGINT, IN to_id BIGINT, IN amount DECIMAL(12,2))
BEGIN
  DECLARE attempt INT DEFAULT 0;
  DECLARE done BOOLEAN DEFAULT FALSE;
  DECLARE n INT;
  WHILE NOT done DO
    BEGIN
      DECLARE EXIT HANDLER FOR 1213
      BEGIN
        ROLLBACK;
        SET attempt = attempt + 1;
        IF attempt >= 5 THEN
          RESIGNAL;
        END IF;
        DO SLEEP(0.005 * attempt * RAND());
      END;
      START TRANSACTION;
      -- A primary-key range scan locks the two rows in ascending id order.
      SELECT COUNT(*) INTO n FROM accounts WHERE id IN (from_id, to_id) FOR UPDATE;
      UPDATE accounts SET balance = balance - amount WHERE id = from_id;
      UPDATE accounts SET balance = balance + amount WHERE id = to_id;
      COMMIT;
      SET done = TRUE;
    END;
  END WHILE;
END //
DELIMITER ;
