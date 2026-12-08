# LoonieTracker

A local Mac app that reads one person's Scotiabank statements and shows where their money goes. Its purpose is to track spending, not to keep a full ledger of money in and out.

## Language

### Money

**Spend**:
Money paid from one of the user's Accounts to someone outside those Accounts, less any Refunds. It is the only flow the app reports on; money coming in is out of scope.
_Avoid_: Debit, outflow, expense, withdrawal

**Transfer**:
Money moving between two of the user's own Accounts, such as paying a Credit Card from a Bank Account. A Transfer is never Spend; transactions in the Transfer Category are left out of every Spend total.
_Avoid_: Internal transfer, movement

**Excluded**:
A transaction the user has taken out of Spend for a stated reason, most often a work expense that will be reimbursed. It keeps its Category and Tags, is left out of every Spend total and every Alert, and can be put back at any time.
_Avoid_: Dismissed (that is for Alerts), hidden, ignored, deleted

**Exclusion Reason**:
Why a transaction is Excluded: Work expense, Paid back by someone else, Not mine, or Other.

**Refund**:
Money a merchant returns on a Credit Card for an earlier purchase. A Refund is matched to that purchase and reduces its Spend, in the purchase's month and Category. Money coming in on a Bank Account is never a Refund.
_Avoid_: Credit, return, reversal

**Cash Back**:
A rewards credit on a Credit Card. It is money coming in, not a Refund, so it never reduces Spend.
_Avoid_: Rewards refund

### Accounts

**Account**:
One Scotiabank account whose Statements the user imports. Every Account is either a Bank Account or a Credit Card.

**Bank Account**:
A chequing or savings Account. The app treats the two alike; a savings Account used for spending is just another Bank Account.
_Avoid_: Chequing account, savings account (as separate kinds)

**Credit Card**:
A Scotiabank credit card Account.

**Statement**:
One imported Scotiabank PDF: one Account over one statement period. Transactions only exist because a Statement brought them in; removing a Statement removes its transactions.
_Avoid_: File, PDF, import

**Statement Month**:
The calendar month a Statement's period ends in. A card Statement for Nov 15 – Dec 14 is the December Statement.

### Grouping

**Category**:
The single group a transaction's Spend belongs to, such as Groceries or Dining. Every transaction has exactly one, so Categories always add up to total Spend.
_Avoid_: Primary category, bucket, type

**Tag**:
A label the user can attach to any number of transactions, cutting across Categories, such as #vacation-2026.
_Avoid_: Label, flag

**Uncategorized**:
The Category a transaction gets when no Rule matches it. It cannot be deleted; its transactions are the user's to-do list for new Rules.

**Rule**:
An instruction that sets a transaction's Category or Tags when it matches.

**Starter Rule**:
A Rule the app adds once, on first launch. After that it is an ordinary Rule the user can edit, reorder or delete; app updates never change it.
_Avoid_: Default rule, built-in rule, system rule

### Alerts

**Alert**:
Something in the user's Spend that looks wrong or worth a look, such as a subscription price increase or a duplicate charge.
_Avoid_: Finding, insight, anomaly

**Handled**:
An Alert the user has dealt with, either Dismissed (never shown again) or Accepted (a new price or a new recurring charge taken as normal, so it alerts again only if it changes again). A Handled Alert can be reopened.
_Avoid_: Snoozed, acknowledged, archived
