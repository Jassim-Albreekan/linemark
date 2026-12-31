import PDFKit
import UIKit
import XCTest

@testable import Runner

final class PaperReaderTests: XCTestCase {
  private let size = CGSize(width: 1240, height: 700)

  private func photo(_ lines: [String]) -> UIImage {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    return UIGraphicsImageRenderer(size: size, format: format).image { page in
      UIColor.white.setFill()
      page.fill(CGRect(origin: .zero, size: size))
      for (i, line) in lines.enumerated() {
        (line as NSString).draw(
          at: CGPoint(x: 80, y: 80 + i * 90), withAttributes: [.font: UIFont.systemFont(ofSize: 42)])
      }
    }
  }

  private func read(_ lines: [String]) throws -> [[Any]] {
    let width = Int(size.width), height = Int(size.height)
    var gray = Data(count: width * height)
    gray.withUnsafeMutableBytes { bytes in
      let page = CGContext(
        data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
      page?.draw(photo(lines).cgImage!, in: CGRect(origin: .zero, size: size))
    }
    return try PaperReader.read(gray, width: width, height: height, columns: false)
  }

  private func text(_ row: [Any]) -> String {
    row.dropFirst().compactMap { ($0 as? [Any])?.first as? String }.joined(separator: " ")
  }

  func testReadsEveryRowWithThePlaceOfEachWord() throws {
    let rows = try read(["Annual leave is 21 days.", "Ask your manager first."])
    XCTAssertEqual(rows.map(text), ["Annual leave is 21 days.", "Ask your manager first."])
    let words = rows[0].dropFirst().compactMap { $0 as? [Any] }
    let left = words.compactMap { $0[2] as? Int }
    XCTAssertEqual(left, left.sorted())
    XCTAssertEqual(Double(left[0]), 80, accuracy: 20)
    XCTAssertEqual(Double(words[0][3] as! Int), 90, accuracy: 25)
    XCTAssertEqual(rows[0][0] as? Bool, true)
  }

  func testReadsArabic() throws {
    let rows = try read(["الإجازة السنوية واحد وعشرون يوما"])
    XCTAssertTrue(rows.map(text).joined(separator: " ").contains("السنوية"), "\(rows)")
  }

  func testAScanBecomesAPdfWithOnePageForEachPhoto() {
    let pdf = PDFDocument(data: PaperReader.pdf(of: [photo(["One"]), photo(["Two"])]))
    XCTAssertEqual(pdf?.pageCount, 2)
    XCTAssertEqual(pdf?.page(at: 0)?.bounds(for: .mediaBox).width ?? 0, 595, accuracy: 1)
  }
}
