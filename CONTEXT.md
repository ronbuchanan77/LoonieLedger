# LoonieTracker

A local Mac app that reads one person's Scotiabank statements and shows where their money goes. Its purpose is to track spending, not to keep a full ledger of money in and out.

## Language

### Money

**Spend**:
Money paid from one of the user's Accounts to someone outside those Accounts, less any Refunds. It is the only flow the app reports on; money coming in is out of scope.
_Avoid_: Debit, outflow, expense, withdrawal

**Transfer**:
Money moving between two of the user's own Accounts. A Transfer is never Spend.
_Avoid_: Internal transfer, movement

**Refund**:
Money a merchant returns to the user for an earlier purchase. A Refund reduces Spend; it is not income.
_Avoid_: Credit, return, reversal

### Accounts

**Account**:
One Scotiabank account whose Statements the user imports. Every Account is either a Bank Account or a Credit Card.

**Bank Account**:
A chequing or savings Account. The app treats the two alike; a savings Account used for spending is just another Bank Account.
_Avoid_: Chequing account, savings account (as separate kinds)

**Credit Card**:
A Scotiabank credit card Account.

### Grouping

**Category**:
The single group a transaction's Spend belongs to, such as Groceries or Dining. Every transaction has exactly one, so Categories always add up to total Spend.
_Avoid_: Primary category, bucket, type

**Tag**:
A label the user can attach to any number of transactions, cutting across Categories, such as #vacation-2026.
_Avoid_: Label, flag

**Rule**:
An instruction that sets a transaction's Category or Tags when it matches. Rules that ship with the app are ordinary Rules: the user can edit, reorder or delete them like their own.
_Avoid_: Default rule, built-in rule, system rule

### Alerts

**Finding**:
Something in the user's Spend that looks wrong or worth a look, such as a subscription price increase or a duplicate charge.
_Avoid_: Alert, insight, anomaly
