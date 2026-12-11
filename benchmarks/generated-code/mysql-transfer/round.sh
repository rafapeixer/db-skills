#!/bin/sh
# One forced deadlock, run inside the container: usage round.sh <from> <to>.
# Session A changes four other rows (so it is the larger transaction), locks
# account 2, waits, then asks for account 1. Meanwhile transfer(from, to)
# locks account 1 and waits for account 2. InnoDB rolls back the smaller
# transaction, the transfer. Prints: <deadlocks> <errors in A> <errors in transfer>.
M="mysql -uroot -px -h127.0.0.1 -N -B t"
dl() { $M -e "SELECT count FROM information_schema.innodb_metrics WHERE name='lock_deadlocks'" 2>/dev/null; }
d0=$(dl)
$M -e "START TRANSACTION;
  UPDATE accounts SET balance = balance + 1 WHERE id IN (5, 6);
  UPDATE accounts SET balance = balance - 1 WHERE id IN (7, 8);
  SELECT balance FROM accounts WHERE id = 2 FOR UPDATE;
  DO SLEEP(0.6);
  SELECT balance FROM accounts WHERE id = 1 FOR UPDATE;
  COMMIT;" > /dev/null 2> /work/ra.txt &
sleep 0.2
$M -e "CALL transfer($1, $2, 1.00)" > /dev/null 2> /work/rb.txt
wait
d1=$(dl)
echo "$((d1 - d0)) $(grep -c ERROR /work/ra.txt) $(grep -c ERROR /work/rb.txt)"
