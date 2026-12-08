# Personal Spending Tracker

A local Mac app that reads one person's Scotiabank statements and shows where their money goes. Its purpose is to track spending, not to keep a full ledger of money in and out.

## Language

**Spend**:
Money paid from one of the user's accounts to someone outside those accounts, less any Refunds. It is the only flow the app reports on; money coming in is out of scope.
_Avoid_: Debit, outflow, expense, withdrawal

**Transfer**:
Money moving between two of the user's own accounts. A Transfer is never Spend.
_Avoid_: Internal transfer, movement

**Refund**:
Money a merchant returns to the user for an earlier purchase. A Refund reduces Spend; it is not income.
_Avoid_: Credit, return, reversal
