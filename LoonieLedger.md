# LoonieTracker: Product & Technical Requirements (v1)

> Domain terms (Spend, Transfer, Refund, Account, Category, Tag, Rule, Starter Rule, Alert) are defined in [`CONTEXT.md`](CONTEXT.md).

## 1. Overview & Goals
Build a fast, local-first, native macOS application in **Swift / SwiftUI** to track personal **Spend** from **Scotiabank PDF bank and credit card statements**. LoonieTracker answers one question: *where is my money going?* It is not a ledger: money coming in (pay, interest, deposits) is out of scope, apart from **Refunds**, which reduce Spend.

**Core Philosophy:**
* **100% Local & Offline (v1):** No cloud sync, no Plaid/Open Banking APIs, no external AI calls in v1. All data lives locally in SQLite on the user's Mac.
* **Deterministic & Auditable:** Every automated tag/category assignment must be traceable to a specific rule or manual edit. Statements are **not** balance-checked: the app does not track account balances at all (see [ADR 0001](docs/adr/0001-no-balance-reconciliation.md)).
* **Future-Ready Architecture:** Data models must cleanly separate raw statement data, normalized merchants, deterministic rules, and generated Alerts so an external LLM integration can be plugged into summarized views in v2 without schema rewrites.

---

## 2. Tech Stack & macOS Architecture
* **Language & UI:** Swift 6+, SwiftUI (`NavigationSplitView` architecture targeting macOS 14 Sonoma / macOS 15 Sequoia+).
* **Charts & Visualization:** Native **Swift Charts** framework.
* **PDF Parsing:** Apple **PDFKit** (`PDFDocument`, `PDFPage`, `PDFSelection` with character/line `CGRect` bounding-box inspection) for native text-layer PDFs, with **Apple Vision** (`VNRecognizeTextRequest`) as a fallback only if a PDF lacks an embedded text layer.
* **Persistence:** Local **SQLite** via **GRDB.swift** (preferred for raw SQL performance, migrations, and complex aggregation queries) or SwiftData. Store the database in `~/Library/Application Support/<AppName>/`.

---

## 3. Core Functional Requirements

### 3.1 Scotiabank PDF Statement Ingestion
Support drag-and-drop or file-picker import of single or multiple Scotiabank PDF statements. Every **Account** is either a **Bank Account** (chequing or savings, treated alike) or a **Credit Card**. USD sections are converted to CAD using the CAD amount printed on the statement; the original USD amount stays visible on the transaction.

**Parser Requirements (Handling Scotiabank PDF Quirks):**
1. **Coordinate-Based Table Extraction:** Do not rely on naive plain-text dumping. Use `PDFKit` bounding boxes (`X` coordinates) to map text tokens into columns (`Date`, `Description`, `Debit/Withdrawal`, `Credit/Deposit`, `Balance`).
2. **Statement Header Metadata Extraction:** Extract Account Type, Masked Account Number/Name, Currency (`CAD`/`USD`), and Statement Period (`Start Date` to `End Date`). Opening and closing balances are not read.
3. **Carry-Forward Dates:** Scotiabank statements often print the date only on the first transaction of a given day and leave the date column blank for subsequent transactions on the same day. The parser must carry forward the last seen valid date within the active table block and resolve the year using the statement period (handling Dec → Jan year rollovers accurately).
4. **Multi-Line Description Folding:** Continuation lines (e.g., merchant location, reference IDs, foreign exchange rates) lack a date and amount/balance in the numeric columns. Fold these lines onto the preceding parent transaction's `raw_description`.
5. **Deduplication Fingerprinting:** Generate a deterministic `import_fingerprint` hash for every transaction:
   * `SHA256(account_id + date + signed_amount + normalized_raw_desc + daily_occurrence_index)`
   * `daily_occurrence_index` ensures two identical purchases on the same day (e.g., two $3.50 coffees) are both imported, while re-importing an overlapping PDF statement skips duplicates automatically.
6. **No balance reconciliation:** Balances are never checked or stored. The `Balance` column is recognised only so its numbers are not mistaken for amounts.
7. **Money coming in:**
   * **Bank Accounts:** money coming in (pay, interest, transfers, e-Transfers from people) is skipped entirely and never stored. If someone pays the user back, the user Excludes the original charge as *Paid back by someone else*.
   * **Credit Cards:** money coming in is read and classified, by editable Starter Rules on the description: **Payments** (e.g. `PAYMENT FROM`, `MB-PAYMENT`) are Transfers; **Cash Back** (e.g. `CASH BACK REWARD`) is stored but never reduces Spend; everything else is a **Refund** (§3.2).
8. **Statement Month:** Every Statement belongs to the calendar month its period **ends** in. A Scotia Visa statement for Nov 15 – Dec 14 is the December Statement. Coverage (which months are loaded) is shown by Statement Month; Spend charts still place each transaction on its own date.
9. **Merchant Normalization:** Maintain immutable `raw_description` alongside a cleaned `merchant_name` (stripping trailing store numbers, transaction codes, city/province suffixes, and `AMZN MKTP` / `SQ *` prefixes via configurable cleanup patterns).

---

### 3.2 Transactions, Categories & Multi-Tagging
* **1-to-1 Category:** Every transaction belongs to exactly one **Category** (e.g., *Groceries, Dining, Utilities, Subscriptions, Housing, Transit, Shopping, Transfer, Uncategorized*) so top-level visualizations always sum cleanly to 100% of Spend.
  * **Uncategorized** is assigned when no Rule matches. It cannot be deleted, and its count is shown as a to-do list for new Rules.
* **Refunds (Credit Cards only):** a Refund is matched to the purchase it belongs to and reduces that purchase's Spend, in the purchase's month and Category (a $200 jacket bought in March and returned in April cancels out in March).
  * **Matching:** same merchant, same Credit Card, purchase within the 120 days before the Refund and at least the Refund's amount; prefer an exact amount, then the most recent. Partial refunds and several Refunds against one purchase are allowed; the total refunded never exceeds the purchase.
  * **No match** (purchase not loaded, merchant name differs): the Refund lowers Spend in the month it lands, in the Category Rules give it, marked **Unmatched Refund** and listed with the to-dos beside Uncategorized so the user can match it.
  * **User control:** **Change match** and **Not a refund for this** on either transaction; the user's choice is a manual override and survives Rule re-runs.
  * **Traceability:** the purchase shows "Refunded $200 on Apr 3"; an import result says when a Refund changed an earlier month ("1 Refund matched to a March purchase: Shopping, March −$200").
  * **Excluded purchases:** a Refund of an Excluded purchase is Excluded too, with the same reason and note, shown as Excluded "with its purchase". Put back on it puts the purchase back too, so a Refund never lowers Spend for a purchase that is still Excluded.
  * **Transfer** holds money moving between the user's own Accounts (e.g., paying the Visa from chequing). It is excluded from every Spend total. Until automatic detection exists (issue #2), Starter Rules catch the obvious cases and the user fixes misses by re-categorizing.
* **Many-to-Many Tags:** Users can attach zero or more flexible tags to any transaction (e.g., `#tax-deductible`, `#reimbursable`, `#vacation-2026`, `#recurring`, `#impulse`).
* **Editing:** Users can edit a transaction's merchant name, category, tags and notes. There is no manual (cash) entry and no transaction splitting in v1.
* **Excluded transactions (work and reimbursed expenses):** Some charges on a statement are not the user's own spending, most often work travel and other expenses that get reimbursed. The user can **Exclude** any transaction with an **Exclusion Reason** (*Work expense*, *Paid back by someone else*, *Not mine*, *Other*) and an optional note (e.g. "Calgary trip").
  * An Excluded transaction keeps its Category and Tags but is left out of every Spend total, chart, comparison and Alert calculation. It is never deleted, and **Put back** reverses it at any time.
  * **At import:** after each import the user can review the newly added transactions and tick any to Exclude before they reach the dashboard. Rules can also Exclude automatically (see §3.3), and those arrive already marked, with the Rule named.
  * **Afterwards:** any transaction can be Excluded from wherever it is shown (merchant list, transactions table, Alert inspection).
  * **Work trip in one go:** pick an Account and a date range; the app lists that range's transactions, the user ticks the ones that were work, and they are Excluded together with one note.
  * **Excluded view:** a list of everything Excluded, grouped by month, with totals per reason and Put back on each row. The Spend dashboard shows the Excluded total for the selected period, linking to this view.
  * Reimbursement itself is **not** tracked (no "awaiting" or "paid back" states): Excluding is the whole feature.
  * Exclusion is recorded like any other edit: by a Rule (with `matched_rule_id`) or by the user (manual override, never undone by re-running Rules).
* **Manual Override Protection:** Setting `is_manual_override = true` prevents future rule re-runs from overwriting user edits unless the user explicitly forces a reset.

---

### 3.3 Deterministic Rules Engine
Allow users to automate categorization and tagging with predictable, transparent rules.

* **Rule Conditions (AND / OR grouping):**
  * Match against `merchant_name` or `raw_description` (`contains`, `starts_with`, `equals`, `regex`).
  * Match against `amount` (`equals`, `greater_than`, `less_than`, `between`).
  * Match against `account` or `day_of_week` (e.g., weekday vs. weekend).
* **Rule Actions:**
  * Set `Primary Category`
  * Exclude from Spend, with an Exclusion Reason (e.g. `LINKEDIN` → Exclude, *Work expense*)
  * Add/Remove `Tags`
  * Override `Normalized Merchant Name`
* **Execution Order & Short-Circuiting:**
  * Rules execute in user-defined priority order (drag-to-reorder list).
  * Each rule has a `"Stop processing further rules"` toggle so specific merchant rules override broad keyword rules.
  * Within one pass, the first matching Rule that sets a Category wins; Tags from every matching Rule add up; the first rename and the first Exclude win.
  * Each Rule can be switched off without deleting it.
  * A Category, Tag or Exclusion the user set by hand is never overwritten when Rules re-run.
  * Store `matched_rule_id` on every auto-tagged transaction so the user can inspect *why* a transaction was categorized a certain way.
* **Starter Rules:** The app ships a set of Starter Rules, added once on first launch. They live in the same list as user-created Rules, with the same abilities to edit, reorder and delete. App updates never change the user's Rules. An optional "Add missing Starter Rules" action restores deleted ones without overwriting edits.
* **Workflow Accelerators:**
  * **"Create Rule from Transaction":** Clicking a button on any edited transaction pre-fills a new rule from that transaction's merchant and category/tags. After the user changes a transaction's Category by hand, the app offers "Do the same for every <merchant>?" which opens this pre-filled Rule.
  * **Merchants with no Rule:** the Rules screen lists merchants whose transactions are Uncategorized, each with **Create Rule…**.
  * **Historical Dry-Run Preview:** Before saving a new or edited rule, show a preview count and sample list of existing non-overridden transactions that will change, with a checkbox to *"Apply retroactively to matching history."*

---

### 3.4 Alerts Engine (12-Month Rolling)
Run deterministic statistical checks whenever a new statement is imported (or on demand) to surface actionable insights without noise.

* **Alert Types to Detect** (Excluded transactions and Transfers are never considered):
  1. **Subscription Price Creep:** Recurring merchant charge with the same cadence (monthly/annual) increases by >3% or >$1.00 compared to prior occurrences.
  2. **New Recurring Charge:** A merchant appears on a regular cadence for the 2nd or 3rd consecutive month.
  3. **Duplicate Charge Alert:** Same merchant and exact same amount within 48 hours.
  4. **Category Velocity Spike:** Current month spending in a category exceeds the trailing 6-month rolling average by >25%.
  5. **Unusual Large Expense:** Single transaction exceeds 3x the median transaction size for that category.
* **Alert Lifecycle States:**
  * `Active (Unread)`: Displayed prominently on the Dashboard / Alerts badge.
  * `Dismissed`: Hidden from active views permanently and **never resurfaced** on future statement imports (deduplicated via a unique `alert_key` such as `price_hike:netflix:2026-11`).
  * `Snoozed / Acknowledged`: Used for price increases—acknowledges the new baseline price so it won't alert again unless the price increases *again*.
* **12-Month Archive View:** A dedicated **Alerts History** view allowing the user to filter and review all active, snoozed, and dismissed Alerts across the last 12 months of statements.

---

### 3.5 Main Landing Page: Spend Dashboard
The app opens on **Spend**. The design was chosen by prototype (`prototypes/dashboard-variants/`, variant B1): a treemap you drill into, with Alerts on top because they are critical and should be resolved quickly.

1. **Top bar:** sections Spend, Statements, Alerts (with a count of Alerts that need a look), Excluded, Transactions, Rules; date range (`This Month`, `Last 3 Months`, `Last 12 Months`, `Custom`) and Account filter.
2. **Alert strip (first thing on the page):** "Needs a look · N", a horizontally scrolling row of Alert cards, each with **Inspect**, **Accept** (price increases and new recurring charges only) and **Dismiss**, plus a link to the Alerts page. When none are open it says so.
3. **Missing Statement warning:** when a month in the selected range has no Statement for an Account, a line says so and links to Statements.
4. **Treemap:** each block is a Category sized by Spend, with share and transaction count; blocks with open Alerts carry a badge. Tapping a Category drills into its merchants; tapping a merchant lists its transactions. A breadcrumb returns to All Spend. The Excluded total for what is shown links to the Excluded view.
5. **Side panel:** Categories (or merchants) ranked, each compared with the previous period; at merchant level, its transactions, each with Exclude / Put back.
6. **Month strip:** Spend per month for the last 12 months (for the open Category when drilled in); tapping a month focuses on it.
7. **Inspect** on an Alert opens its Category (and merchant, if any) for that month.

### 3.6 Statements Screen
* **Import:** a drop zone plus **Choose PDFs…** (and on the Mac, dropping PDFs anywhere on the window or File › Import Statements, ⌘I). Several files at once. Each file shows progress, then a result: added (Account, period, transactions added, Spend, and any Refunds that changed earlier months), skipped as a duplicate, or could not be read.
* **Review after import:** the newly added transactions are listed so the user can tick and Exclude any (see §3.2) before they reach the dashboard.
* **What's loaded:** a grid with one row per Account and one cell per Statement Month for the last 12 months, showing each Statement's transaction count; missing months are clearly marked and tapping one starts an import.
* **All Statements:** Account, period, file name, transactions, Spend, import date, and **Remove** (with confirmation; removes that Statement's transactions).

### 3.7 Alerts Screen
* Tabs **Needs a look**, **Handled** and **All**; filter by Alert type; grouped by month, last 12 months.
* Handled Alerts show what happened and when ("Dismissed Apr 30", "New price accepted Feb 12", "Refunded Apr 3") with **Reopen** and **Inspect**.
* **Settled by a Refund:** when a Refund fully covers a purchase with an open Possible duplicate or Unusual expense Alert, the Alert moves to Handled as "Refunded" automatically. Totals are recalculated, so Category spike Alerts that no longer hold are withdrawn.

### 3.9 Transactions Screen
* Every transaction, newest first, with search (merchant, bank description, #tag, amount) and filters: All / Uncategorized / Excluded / Transfers, Account, Category and Tag.
* Each row shows the Category as an editable picker, with whether it came from a Rule, from the user, or from no Rule.
* **Tags summary:** one card per Tag with its Spend and transaction count; tapping one filters to it. A Tag can be renamed everywhere (transactions and Rules) or removed from all transactions.
* **Bulk edit:** select rows, then Set Category, Add a Tag, or Exclude.
* **Transaction details panel:** bank description, Category and why it has it (link to the Rule, or "You set this" with a reset), Tags (add, remove, suggestions), Exclude / Put back, the Rules that matched in order, and **Create a Rule from this…**.

### 3.8 Excluded Screen
* Totals per Exclusion Reason; **Mark a work trip** (Account, From, To, trip name, tick, Exclude together); every Excluded transaction grouped by month with who Excluded it (the user or a named Rule) and **Put back**.

---

## 4. Suggested SQLite Data Schema

```sql
CREATE TABLE accounts (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,                 -- e.g., "Scotia Momentum Visa", "Preferred Package"
    institution TEXT DEFAULT 'Scotiabank',
    account_type TEXT NOT NULL,         -- 'bank' | 'credit_card'
    currency TEXT DEFAULT 'CAD',
    last_four TEXT
);

CREATE TABLE statements (
    id TEXT PRIMARY KEY,
    account_id TEXT NOT NULL REFERENCES accounts(id),
    file_name TEXT NOT NULL,
    file_hash TEXT UNIQUE NOT NULL,
    period_start DATE NOT NULL,
    period_end DATE NOT NULL,
    statement_month TEXT NOT NULL,       -- 'YYYY-MM': the month period_end falls in
    imported_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE categories (
    id TEXT PRIMARY KEY,
    name TEXT UNIQUE NOT NULL,
    color_hex TEXT NOT NULL,
    icon_name TEXT NOT NULL,             -- SF Symbol name
    is_transfer BOOLEAN DEFAULT 0,       -- excluded from Spend totals
    is_deletable BOOLEAN DEFAULT 1       -- 0 for Uncategorized
);

CREATE TABLE rules (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    priority INTEGER NOT NULL,
    is_enabled BOOLEAN DEFAULT 1,
    stop_processing BOOLEAN DEFAULT 1,
    conditions_json TEXT NOT NULL,       -- Structured condition tree
    target_category_id TEXT REFERENCES categories(id),
    override_merchant_name TEXT,
    add_tags_json TEXT,                  -- Array of tag names to attach
    exclusion_reason TEXT,               -- Set: matching transactions are Excluded with this reason
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE transactions (
    id TEXT PRIMARY KEY,
    account_id TEXT NOT NULL REFERENCES accounts(id),
    statement_id TEXT NOT NULL REFERENCES statements(id),
    import_fingerprint TEXT UNIQUE,
    txn_date DATE NOT NULL,
    raw_description TEXT NOT NULL,
    merchant_name TEXT NOT NULL,
    kind TEXT NOT NULL DEFAULT 'purchase', -- 'purchase' | 'refund' | 'card_payment' | 'cash_back'
    amount_cents INTEGER NOT NULL,       -- CAD cents. Positive = Spend, negative = Refund
    refund_of_transaction_id TEXT REFERENCES transactions(id), -- Purchase this Refund is matched to (NULL = unmatched)
    refund_match_is_manual BOOLEAN DEFAULT 0,
    original_amount_cents INTEGER,       -- Set when converted from USD
    original_currency TEXT,
    category_id TEXT REFERENCES categories(id),
    matched_rule_id TEXT REFERENCES rules(id),
    is_manual_override BOOLEAN DEFAULT 0,
    is_excluded BOOLEAN DEFAULT 0,       -- Left out of Spend and Alerts
    exclusion_reason TEXT,               -- 'work' | 'paid_back' | 'not_mine' | 'other'
    exclusion_note TEXT,                 -- e.g. 'Calgary trip'
    notes TEXT,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE tags (
    id TEXT PRIMARY KEY,
    name TEXT UNIQUE NOT NULL,
    color_hex TEXT
);

CREATE TABLE transaction_tags (
    transaction_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE CASCADE,
    tag_id TEXT NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
    PRIMARY KEY (transaction_id, tag_id)
);

CREATE TABLE alerts (
    id TEXT PRIMARY KEY,
    alert_key TEXT UNIQUE NOT NULL,      -- Prevents re-creating dismissed alerts
    alert_type TEXT NOT NULL,          -- 'price_increase' | 'duplicate' | 'velocity_spike' | etc.
    title TEXT NOT NULL,
    summary TEXT NOT NULL,
    severity TEXT NOT NULL,              -- 'info' | 'warning'
    related_merchant TEXT,
    related_category_id TEXT REFERENCES categories(id),
    related_txn_ids_json TEXT,
    period_start DATE NOT NULL,
    period_end DATE NOT NULL,
    status TEXT NOT NULL DEFAULT 'active', -- 'active' | 'accepted' | 'dismissed' | 'refunded'
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    updated_at DATETIME DEFAULT CURRENT_TIMESTAMP
);
```

---

## 5. Milestones

* **Milestone 1: The basic app**
  * GRDB SQLite database, migrations, default Categories (including Uncategorized and Transfer) and Starter Rules.
  * `PDFKit` coordinate-based Scotiabank statement parser with carry-forward dates, multi-line folding and deduplication hashing, with unit tests.
  * Rules engine with priority order, dry-run preview and `"Create Rule from Transaction"`.
  * `NavigationSplitView` shell with a searchable transactions table where Category and Tags can be edited.
  * Excluding transactions (single, at import review, work-trip range, by Rule) and the Excluded view.
  * The Spend dashboard (§3.5: Alert strip placeholder, treemap drill-down, side panel, month strip) and the Statements screen (§3.6).
* **Milestone 2: Dashboard polish**
  * Tag breakdown, Custom date ranges, Account filter, and the Excluded screen's totals (§3.8).
* **Milestone 3: Alerts**
  * Alert detection, the live Alert strip, Accept/Dismiss/Reopen persistence and the Alerts screen (§3.7).

Refunds (§3.1 item 7, §3.2) are part of Milestone 1's parser; settling Alerts by Refund is part of Milestone 3. Deferred: automatic Transfer detection (issue #2).
