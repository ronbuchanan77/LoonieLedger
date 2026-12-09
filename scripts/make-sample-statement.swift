#!/usr/bin/env swift
// Draws a small, anonymised Scotiabank-like chequing Statement as a PDF with a
// real text layer, for the smoke test. All data is made up.
//
// Usage: swift scripts/make-sample-statement.swift <output.pdf>

import AppKit
import CoreText
import Foundation

let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first
    ?? "Packages/LoonieCore/Tests/LoonieCoreTests/Resources/sample-chequing-statement.pdf")

var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792) // US Letter
// Fixed metadata so the file is the same every time it's generated.
let info: [CFString: Any] = [
    kCGPDFContextCreator: "LoonieTracker sample generator",
    kCGPDFContextTitle: "Sample chequing statement",
]
guard let context = CGContext(output as CFURL, mediaBox: &mediaBox, info as CFDictionary) else {
    fatalError("Cannot create \(output.path)")
}

let regular = CTFontCreateWithName("Helvetica" as CFString, 9, nil)
let bold = CTFontCreateWithName("Helvetica-Bold" as CFString, 9, nil)
let title = CTFontCreateWithName("Helvetica-Bold" as CFString, 16, nil)

/// Draws text with its left edge (or right edge) at x, `top` points from the top.
func draw(_ text: String, x: CGFloat, top: CGFloat, font: CTFont = regular, rightAligned: Bool = false) {
    let attributes: [NSAttributedString.Key: Any] = [.font: font]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    let width = CTLineGetTypographicBounds(line, nil, nil, nil)
    context.textPosition = CGPoint(x: rightAligned ? x - CGFloat(width) : x, y: mediaBox.height - top)
    CTLineDraw(line, context)
}

let dateX: CGFloat = 40, descriptionX: CGFloat = 90
let withdrawnRight: CGFloat = 400, depositedRight: CGFloat = 490, balanceRight: CGFloat = 572

let rows: [(date: String, description: String, withdrawn: String?, deposited: String?, balance: String)] = [
    ("Feb 1", "Opening Balance", nil, nil, "1,500.00"),
    ("Feb 3", "POS Purchase LOBLAWS #1032", "45.67", nil, "1,454.33"),
    ("Feb 5", "Payroll Deposit ACME CORP", nil, "2,000.00", "3,454.33"),
    ("Feb 6", "POS Purchase SHOPPERS DRUG MART #0841", "12.30", nil, "3,442.03"),
    ("Feb 9", "Bill Payment ROGERS WIRELESS", "120.05", nil, "3,321.98"),
    ("Feb 21", "POS Purchase TIM HORTONS #2231", "3.50", nil, "3,318.48"),
    ("Feb 28", "Closing Balance", nil, nil, "3,318.48"),
]

context.beginPDFPage(nil)
draw("Scotiabank", x: 40, top: 50, font: title)
draw("Basic Bank Account", x: 40, top: 80, font: bold)
draw("Account number", x: 40, top: 96)
draw("12345 00123 45", x: 130, top: 96)
draw("Statement period Feb 1, 2026 to Feb 28, 2026", x: 40, top: 112)
draw("SAMPLE ONLY - made-up data for testing", x: 40, top: 128)

let headerTop: CGFloat = 160
draw("Date", x: dateX, top: headerTop, font: bold)
draw("Transactions", x: descriptionX, top: headerTop, font: bold)
draw("Amounts withdrawn ($)", x: withdrawnRight, top: headerTop, font: bold, rightAligned: true)
draw("Amounts deposited ($)", x: depositedRight, top: headerTop, font: bold, rightAligned: true)
draw("Balance ($)", x: balanceRight, top: headerTop, font: bold, rightAligned: true)

var top = headerTop + 20
for row in rows {
    draw(row.date, x: dateX, top: top)
    draw(row.description, x: descriptionX, top: top)
    if let amount = row.withdrawn { draw(amount, x: withdrawnRight, top: top, rightAligned: true) }
    if let amount = row.deposited { draw(amount, x: depositedRight, top: top, rightAligned: true) }
    draw(row.balance, x: balanceRight, top: top, rightAligned: true)
    top += 16
}
draw("Page 1 of 1", x: 40, top: 760)
context.endPDFPage()
context.closePDF()
print("Wrote \(output.path)")
