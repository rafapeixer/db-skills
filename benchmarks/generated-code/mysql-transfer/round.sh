#!/bin/sh
# One forced deadlock, run inside the container: usage round.sh <from> <to>.
# Session A changes four other rows (so it is the larger transaction), locks
# account 2, waits, then asks for account 1. Meanwhile transfer(from, to)
# locks account 1 and waits for account 2. InnoDB rolls back the smaller
# transaction, the transfer.
#
# When the transfer reaches the caller as an error, the round also checks that
# the loss is clean, so a caller that retries can rely on it: accounts 1 and 2
# hold the balances they had before the call, the error is 1213, and calling
# transfer() once more moves the money.
#
# Prints: <deadlocks> <errors in A> <errors in transfer> <clean loss: 1|0|->
# ("-" when the transfer did not fail).
M="mysql -uroot -px -h127.0.0.1 -N -B t"
dl() { $M -e "SELECT count FROM information_schema.innodb_metrics WHERE name='lock_deadlocks'" 2>/dev/null; }
bal() { $M -e "SELECT GROUP_CONCAT(balance ORDER BY id) FROM accounts WHERE id IN (1, 2)" 2>/dev/null; }
d0=$(dl)
b0=$(bal)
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
# Balances of accounts 1 and 2 after one transfer of 1.00 from $1 to $2.
moved() { echo "$1" | awk -F, -v f="$2" '{ a = $1; b = $2; if (f == 1) { a -= 1; b += 1 } else { a += 1; b -= 1 } printf "%.2f,%.2f", a, b }'; }
eb=$(grep -c ERROR /work/rb.txt)
clean=-
if [ "$eb" = 0 ]; then
  # No error must mean the money moved; a handler that swallows the deadlock
  # returns success with nothing done. Count that as a transfer lost uncleanly.
  [ "$(bal)" = "$(moved "$b0" "$1")" ] || { eb=1; clean=0; }
else
  clean=0
  if [ "$(bal)" = "$b0" ] && grep -qE 'ERROR 1213|\(40001\)' /work/rb.txt \
     && $M -e "CALL transfer($1, $2, 1.00)" > /dev/null 2>&1 \
     && [ "$(bal)" = "$(moved "$b0" "$1")" ]; then
    clean=1
  fi
fi
echo "$((d1 - d0)) $(grep -c ERROR /work/ra.txt) $eb $clean"
