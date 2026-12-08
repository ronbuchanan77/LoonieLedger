# PROTOTYPE: dashboard variants (throwaway)

Question: what should the LoonieTracker dashboard look like, and how should it work?

Three clickable directions, all running on the same made-up sample data (one year of 2026 Spend):

- **A: Ranked bars + table** (`Main.dc.html`): sidebar app, Spend total, Alert cards, ranked Category bars, a month-by-month stacked chart, and a transactions table where you can change a Category in place.
- **B: Treemap drill-down** (`Treemap.dc.html`): Categories as sized blocks; click into merchants, then into transactions. A month strip filters time.
- **C: Category × month heatmap** (`Heatmap.dc.html`): a grid of every Category against every month, shaded by amount or by change from usual, with Alerts marked on the squares.

`index.html` is the same three variants as one plain web page that works anywhere, including on an iPad: switch between them with the bar at the bottom. The `.dc.html` files are the same designs for the claude.ai Design canvas. They are not app code. Once a direction is chosen, the winner gets rebuilt in SwiftUI and this folder is deleted.
