import CoreGraphics
import XCTest
@testable import PrintCore

final class ITPP129Tests: XCTestCase {
    func testShippingLabelInBothOrientations() throws {
        var raster = RasterOptions()
        raster.dpi = 203
        raster.maxWidthDots = 864
        var options = TSPLOptions()
        options.dpi = 203
        for landscape in [false, true] {
            let page = landscape ? CGSize(width: 432, height: 288) : LabelMedia.default.sizePoints
            let label = Rasterizer.render(contentSize: page, options: raster, antialias: false) { ctx, _ in
                ctx.setFillColor(gray: 0, alpha: 1)
                ctx.fill(CGRect(x: 32, y: 32, width: 203, height: 6))
            }
            XCTAssertEqual(label.rotated, landscape)
            XCTAssertEqual(label.bitmap.width, 812)
            XCTAssertEqual(label.bitmap.height, 1218)
            XCTAssertEqual(label.bitmap.bytesPerRow, 102)
            let bytes = TSPLEncoder.encode(label.bitmap, options: options)
            let text = String(decoding: bytes, as: UTF8.self)
            XCTAssertTrue(text.contains("SIZE 101.6 mm,152.4 mm\r\n"))
            XCTAssertTrue(text.contains("BITMAP "))
            XCTAssertEqual(text.components(separatedBy: "PRINT ").count, 2)
            XCTAssertTrue(text.hasSuffix("PRINT 1,1\r\n"))
        }
    }
}

extension ITPP129Tests {
    func testPrinterNotifications() {
        // Actual FF01 payloads observed during the 4x6 hardware test.
        let both = Array("SSSGETPRINTING:DOING\r\nSSSGETPRINTING:DONE\r".utf8)
        for split in 0...both.count {
            var parser = PrinterReply()
            let start = parser.consume(both.prefix(split))
            XCTAssertEqual(start + parser.consume(both.dropFirst(split)), [.printing, .done])
        }
        var parser = PrinterReply()
        XCTAssertEqual(parser.consume("UNKNOWN\r\nSSSGETPAPER:JAM\r".utf8), [.problem("Paper jam")])
        XCTAssertEqual(parser.consume("SSSGETPRINTING:DO".utf8), [])
    }
}
