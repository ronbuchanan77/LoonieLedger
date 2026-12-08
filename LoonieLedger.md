# LoonieTracker: Product & Technical Requirements (v1)

> Domain terms (Spend, Transfer, Refund, Account, Category, Tag, Rule, Starter Rule, Alert) are defined in [`CONTEXT.md`](CONTEXT.md).

## 1. Overview & Goals
Build a fast, local-first, native macOS application in **Swift / SwiftUI** to track personal **Spend** from **Scotiabank PDF bank and credit card statements**. LoonieTracker answers one question: *where is my money going?* It is not a ledger: money coming in (pay, interest, deposits) is out of scope, apart from **Refunds**, which reduce Spend.

**Core Philosophy:**
* **100% Local & Offline (v1):** No cloud sync, no Plaid/Open Banking APIs, no external AI calls in v1. All data lives locally in SQLite on the user's Mac.
* **Deterministic & Auditable:** Every automated tag/category assignment must be traceable to a specific rule or manual edit. Whether statements are still balance-checked (which needs money-coming-in rows) is open: see issue #1.
* **Future-Ready Architecture:** Data models must cleanly separate raw statement data, normalized merchants, deterministic rules, and generated Alerts so an external LLM integration can be plugged into summarized views in v2 without schema rewrites.

---

## 2. Tech Stack & macOS Architecture
* **Language & UI:** Swift 6+, SwiftUI (`NavigationSplitView` architecture targeting macOS 14 Sonoma / macOS 15 Sequoia+).
* **Charts & Visualization:** Native **Swift Charts** framework.
* **PDF Parsing:** Apple **PDFKit** (`PDFDocument`, `PDFPage`, `PDFSelection` with character/line `CGRect` bounding-box inspection) for native text-layer PDFs, with **Apple Vision** (`VNRecognizeTextRequest`) as a fallback only if a PDF lacks an embedded text layer.
* **Persistence:** Local **SQLite** via **GRDB.swift** (preferred for raw SQL performance, migrations, and complex aggregation queries) or SwiftData. Store the database in `~/Library/Application Support/<AppName>/`.

---

## 3. Core Functional Requirements

### 3.1 Scotiabank PDF Statement Ingestion & Reconciliation
Support drag-and-drop or file-picker import of single or multiple Scotiabank PDF statements. Every **Account** is either a **Bank Account** (chequing or savings, treated alike) or a **Credit Card**. USD sections are converted to CAD using the CAD amount printed on the statement; the original USD amount stays visible on the transaction.

**Parser Requirements (Handling Scotiabank PDF Quirks):**
1. **Coordinate-Based Table Extraction:** Do not rely on naive plain-text dumping. Use `PDFKit` bounding boxes (`X` coordinates) to map text tokens into columns (`Date`, `Description`, `Debit/Withdrawal`, `Credit/Deposit`, `Balance`).
2. **Statement Header Metadata Extraction:** Extract Account Type, Masked Account Number/Name, Currency (`CAD`/`USD`), Statement Period (`Start Date` to `End Date`), Opening Balance, and Closing Balance.
3. **Carry-Forward Dates:** Scotiabank statements often print the date only on the first transaction of a given day and leave the date column blank for subsequent transactions on the same day. The parser must carry forward the last seen valid date within the active table block and resolve the year using the statement period (handling Dec → Jan year rollovers accurately).
4. **Multi-Line Description Folding:** Continuation lines (e.g., merchant location, reference IDs, foreign exchange rates) lack a date and amount/balance in the numeric columns. Fold these lines onto the preceding parent transaction's `raw_description`.
5. **Deduplication Fingerprinting:** Generate a deterministic `import_fingerprint` hash for every transaction:
   * `SHA256(account_id + date + signed_amount + normalized_raw_desc + daily_occurrence_index)`
   * `daily_occurrence_index` ensures two identical purchases on the same day (e.g., two $3.50 coffees) are both imported, while re-importing an overlapping PDF statement skips duplicates automatically.
6. **Math Reconciliation** *(open: depends on how money coming in is handled, see issue #1)*:
   * Verify `Opening Balance + Sum(Credits) - Sum(Debits) == Closing Balance` (and verify row-by-row running balances where present).
   * Mark statement status as `Verified` or `Needs Review` (if there is a penny discrepancy), surfacing a side-by-side inspection view against the PDF if reconciliation fails.
7. **Merchant Normalization:** Maintain immutable `raw_description` alongside a cleaned `merchant_name` (stripping trailing store numbers, transaction codes, city/province suffixes, and `AMZN MKTP` / `SQ *` prefixes via configurable cleanup patterns).

---

### 3.2 Transactions, Categories & Multi-Tagging
* **1-to-1 Category:** Every transaction belongs to exactly one **Category** (e.g., *Groceries, Dining, Utilities, Subscriptions, Housing, Transit, Shopping, Transfer, Uncategorized*) so top-level visualizations always sum cleanly to 100% of Spend.
  * **Uncategorized** is assigned when no Rule matches. It cannot be deleted, and its count is shown as a to-do list for new Rules.
  * **Transfer** holds money moving between the user's own Accounts (e.g., paying the Visa from chequing). It is excluded from every Spend total. Until automatic detection exists (issue #2), Starter Rules catch the obvious cases and the user fixes misses by re-categorizing.
* **Many-to-Many Tags:** Users can attach zero or more flexible tags to any transaction (e.g., `#tax-deductible`, `#reimbursable`, `#vacation-2026`, `#recurring`, `#impulse`).
* **Editing:** Users can edit a transaction's merchant name, category, tags and notes. There is no manual (cash) entry and no transaction splitting in v1.
* **Excluded transactions (work and reimbursed expenses):** Some charges on a statement are not the user's own spending, most often work travel and other expenses that get reimbursed. The user can **Exclude** any transaction with an **Exclusion Reason** (*Work expense*, *Paid back by someone else*, *Not mine*, *Other*) and an optional note (e.g. "Calgary trip").
  * An Excluded transaction keeps its Category and Tags but is left out of every Spend total, chart, comparison and Alert calculation. It is never deleted, and **Put back** reverses it at any time.
  * **At import:** after each import the user can review the newly added transactions and tick any to Exclude before they reach the dashboard. Rules can also Exclude automatically (see §3.3), and those arrive already marked, with the Rule named.
  * **Afterwards:** any transaction can be Excluded from wherever it is shown (merchant list, transactions table, Alert inspection).
  * **Work trip in one go:** pick an Account and a date range; the app lists that range's transactions, the user ticks the ones that were work, and they are Excluded together with one note.
  * **Excluded view:** a list of everything Excluded, grouped by month, with totals per reason and Put back on each row. The Spend dashboard shows the Excluded total for the selected period, linking to this view.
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
  * Store `matched_rule_id` on every auto-tagged transaction so the user can inspect *why* a transaction was categorized a certain way.
* **Starter Rules:** The app ships a set of Starter Rules, added once on first launch. They live in the same list as user-created Rules, with the same abilities to edit, reorder and delete. App updates never change the user's Rules. An optional "Add missing Starter Rules" action restores deleted ones without overwriting edits.
* **Workflow Accelerators:**
  * **"Create Rule from Transaction":** Clicking a button on any edited transaction pre-fills a new rule from that transaction's merchant and category/tags.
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

### 3.5 Main Landing Page: Data Visualization Dashboard
The app opens directly to the **Dashboard**, designed around clarity and immediate drill-down:

1. **Global Controls Bar:**
   * Date Range Selector (`This Month`, `Last 3 Months`, `Last 12 Months`, `Year to Date`, `Custom`).
   * Account Filter (`All Accounts`, or specific Accounts).
2. **Spend Summary:** Total Spend for the selected period vs. prior period. No income, cash-flow or savings-rate figures: the dashboard is about where money goes out.
3. **Interactive Visualizations (Swift Charts):**
   * **Monthly Spending Trend:** Stacked bar chart by Primary Category over the selected period.
   * **Category & Tag Breakdown:** Donut/horizontal bar chart showing spending share by Category, with a segmented toggle to view by **Tags**.
   * **Top Merchants Leaderboard:** Ranked list of top merchants by total spend and transaction count.
4. **Actionable Alerts Strip:**
   * Compact horizontal card strip at the top/side of the dashboard showing `Active` Alerts with one-click **Dismiss**, **Acknowledge**, or **Inspect Transactions** buttons.
5. **Interactive Drill-Down Drawer/Table:**
   * Clicking any bar segment, category slice, merchant row, or Alert immediately filters a live transaction table below (or in an inspector pane) so the user can inspect, re-tag, or re-categorize transactions in place and watch charts update reactively.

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
    opening_balance_cents INTEGER NOT NULL,
    closing_balance_cents INTEGER NOT NULL,
    reconciliation_status TEXT NOT NULL, -- 'verified' | 'needs_review'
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
    amount_cents INTEGER NOT NULL,       -- CAD cents. Positive = Spend, negative = Refund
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
    status TEXT NOT NULL DEFAULT 'active', -- 'active' | 'snoozed' | 'dismissed'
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
  * One dashboard chart: Spend by Category for the selected date range, clickable to see its transactions.
* **Milestone 2: Full dashboard**
  * Monthly trend, Tag breakdown, Top Merchants and the remaining drill-downs from §3.5.
* **Milestone 3: Alerts**
  * Alert detection, the dashboard Alerts strip, Dismiss/Snooze persistence and the 12-month Alerts History view.

Deferred: money coming in and Refund detection (issue #1); automatic Transfer detection (issue #2).
