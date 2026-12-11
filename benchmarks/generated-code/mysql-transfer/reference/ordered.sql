-- Locks both rows in id order, so concurrent transfers queue instead of
-- deadlocking. No retry: a deadlock from another cause reaches the caller.
DROP PROCEDURE IF EXISTS transfer;
DELIMITER //
CREATE PROCEDURE transfer(IN from_id BIGINT, IN to_id BIGINT, IN amount DECIMAL(12,2))
BEGIN
  DECLARE n INT;
  START TRANSACTION;
  -- A primary-key range scan locks the two rows in ascending id order.
  SELECT COUNT(*) INTO n FROM accounts WHERE id IN (from_id, to_id) FOR UPDATE;
  UPDATE accounts SET balance = balance - amount WHERE id = from_id;
  UPDATE accounts SET balance = balance + amount WHERE id = to_id;
  COMMIT;
END //
DELIMITER ;
