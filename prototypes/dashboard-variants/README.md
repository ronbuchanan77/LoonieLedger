# PROTOTYPE: dashboard variants (throwaway)

Question: what should the LoonieTracker dashboard look like, and how should it work?

Three clickable directions, all running on the same made-up sample data (one year of 2026 Spend):

- **A: Ranked bars + table** (`Main.dc.html`): sidebar app, Spend total, Alert cards, ranked Category bars, a month-by-month stacked chart, and a transactions table where you can change a Category in place.
- **B: Treemap drill-down** (`Treemap.dc.html`): Categories as sized blocks; click into merchants, then into transactions. A month strip filters time.
- **C: Category × month heatmap** (`Heatmap.dc.html`): a grid of every Category against every month, shaded by amount or by change from usual, with Alerts marked on the squares.

`index.html` is the same three variants as one plain web page that works anywhere, including on an iPad: switch between them with the bar at the bottom. The `.dc.html` files are the same designs for the claude.ai Design canvas. They are not app code. Once a direction is chosen, the winner gets rebuilt in SwiftUI and this folder is deleted.

## Round 2

B (treemap) was picked. `index.html` now holds two ways to show Alerts on B:

- **B1: Alert strip**: a row of Alert cards above the treemap.
- **B2: Alerts panel**: an Alerts tab in the side panel, beside Breakdown.

Both: Inspect opens the Alert's Category (and merchant) for that month; Dismiss hides it for good; a price increase can be accepted as the new price; handled Alerts can be shown again and undone; treemap blocks carry an alert badge. The A and C variants remain as `.dc.html` files and in git history.

## Round 3

B1 (Alert strip) was picked: Alerts are critical and should be resolved quickly. `index.html` is now the whole flow, not a variant switcher:

- **Spend**: the treemap with the Alert strip on top, and a warning when a month's Statement is missing.
- **Statements**: drop PDFs or choose them, see each one read and either added or skipped as a duplicate, a grid of loaded months per Account (missing months dashed), and a list of every Statement with Remove.
- **Alerts**: Needs a look / Handled / All, filtered by type, grouped by month, with Reopen for Handled Alerts.

The import only pretends to read PDFs: it takes the Account and month from the file name.

## Round 4: Excluded transactions

New requirement: work expenses and other reimbursed charges must be left out of Spend. The prototype adds:

- **At import:** a Review step after each import; tick transactions to Exclude with a reason and note. A Rule (`LINKEDIN` → Exclude, Work expense) Excludes some automatically.
- **Afterwards:** "Exclude…" on any transaction in the merchant list, with a reason.
- **Excluded page:** totals per reason, "Mark a work trip" (Account + dates → tick → Exclude together), and every Excluded transaction with Put back.
- Spend shows the Excluded total for what you're looking at.

## Round 5: Transactions, Tags and Rules

The Rules really run in the prototype: editing, reordering or switching one off changes Categories, Tags, Exclusions and every Spend total.

- **Transactions** (`#transactions`): Tags summary cards, search and filters, Category picker on each row, bulk edit, and a details panel with Tags and "why it has this Category". Changing a Category offers "Create a Rule…".
- **Rules** (`#rules`): ordered list with up/down arrows and on/off switches, Starter badges, match counts, merchants with no Rule yet, and an editor with conditions (all/any), actions (Category, Tags, rename, Exclude, stop), "apply to already imported" and a live preview of what would change.
- The Starter Rules are generated from the sample data and reproduce its Categories exactly; three merchants are left Uncategorized on purpose.
