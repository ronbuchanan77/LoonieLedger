/// One word from a PDF's text layer, where it sits on its page.
///
/// This is the Statement Reader's whole input: the PDF adapter turns every
/// page into positioned words, and the Reader works only from these.
public struct PositionedWord: Hashable, Sendable, Codable {
    public var text: String
    /// 1-based page number.
    public var page: Int
    public var box: WordBox

    public init(text: String, page: Int, box: WordBox) {
        self.text = text
        self.page = page
        self.box = box
    }
}

/// A word's bounding box in page points.
///
/// The origin is the **top-left** corner of the page and y grows **downward**,
/// so words further down the page have larger y (the PDF adapter flips
/// PDFKit's bottom-left coordinates into this).
public struct WordBox: Hashable, Sendable, Codable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var minX: Double { x }
    public var maxX: Double { x + width }
    public var midX: Double { x + width / 2 }
    public var minY: Double { y }
    public var maxY: Double { y + height }
    public var midY: Double { y + height / 2 }
}
