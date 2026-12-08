# No balance reconciliation

LoonieTracker never reads or checks account balances: a Statement is not verified against `opening + credits − debits = closing`. The app only reports where money goes out (Spend), so balances and money coming in are outside its purpose, and the owner chose not to track them at all. The trade-off is that a row the parser misses or misreads will not be caught automatically; the defence is careful, well-tested parsing of each Scotiabank layout plus the Review step after each import, where the user sees every new transaction.
