import Flutter
import UIKit
import Vision
import VisionKit

/// Scans paper and reads its text, with what every iPhone already has. The other side is lib/Providers/paper_reader.dart.
final class PaperReader: NSObject, VNDocumentCameraViewControllerDelegate {
  private let channel: FlutterMethodChannel
  private let worker = DispatchQueue(label: "linemark.paper", qos: .userInitiated)
  private var reading: VNRecognizeTextRequest?
  private var scanned: FlutterResult?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "linemark/paper", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "read":
      guard let arguments = call.arguments as? [String: Any],
        let gray = arguments["gray"] as? FlutterStandardTypedData,
        let width = arguments["width"] as? Int, let height = arguments["height"] as? Int,
        let columns = arguments["columns"] as? Bool
      else { return result(FlutterError(code: "not_read", message: "arguments", details: nil)) }
      let request = VNRecognizeTextRequest()
      request.progressHandler = { [weak self] _, progress, _ in
        DispatchQueue.main.async { self?.channel.invokeMethod("progress", arguments: Int(progress * 100)) }
      }
      reading = request
      worker.async {
        let answer = Result { try Self.read(gray.data, width: width, height: height, columns: columns, with: request) }
        DispatchQueue.main.async {
          switch answer {
          case .success(let rows): result(rows)
          case .failure: result(FlutterError(code: "not_read", message: "Vision", details: nil))
          }
        }
      }
    case "stop":
      reading?.cancel()
      result(nil)
    case "canScan":
      result(VNDocumentCameraViewController.isSupported)
    case "scan":
      scan(result)
    case "memory":
      result(Int(ProcessInfo.processInfo.physicalMemory / 1024))
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: Reading

  private struct Line {
    let words: [[Any]]
    let box: CGRect
    let arabic: Bool
  }

  /// One list for each row: whether it starts a paragraph, then its words with how sure they are and their place.
  static func read(
    _ gray: Data, width: Int, height: Int, columns: Bool, with request: VNRecognizeTextRequest = .init()
  ) throws -> [[Any]] {
    guard let provider = CGDataProvider(data: gray as CFData),
      let photo = CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0), provider: provider,
        decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    else { throw CocoaError(.fileReadCorruptFile) }
    request.recognitionLevel = .accurate
    // Older versions of iOS do not know Arabic.
    let known = try request.supportedRecognitionLanguages()
    request.recognitionLanguages = ["ar-SA", "en-US"].filter(known.contains)
    try VNImageRequestHandler(cgImage: photo).perform([request])

    let size = CGSize(width: width, height: height)
    let lines = (request.results ?? []).compactMap { line(of: $0, on: size) }
    let rows = columns ? lines.map { [$0] } : sameHeight(lines)
    var below: CGFloat?
    return rows.map { row in
      let top = row.map(\.box.minY).min() ?? 0, bottom = row.map(\.box.maxY).max() ?? 0
      let starts = below.map { top - $0 > (bottom - top) * 0.7 || top < $0 - (bottom - top) } ?? true
      below = bottom
      return [starts] + row.flatMap { $0.words as [Any] }
    }
  }

  /// Vision counts from the bottom of the page and from 0 to 1. The app wants pixels from the top.
  private static func line(of found: VNRecognizedTextObservation, on size: CGSize) -> Line? {
    guard let best = found.topCandidates(1).first else { return nil }
    func place(_ box: CGRect) -> CGRect {
      CGRect(
        x: box.minX * size.width, y: (1 - box.maxY) * size.height,
        width: box.width * size.width, height: box.height * size.height)
    }
    let words: [[Any]] = best.string.split(whereSeparator: \.isWhitespace).map { word in
      let exact = try? best.boundingBox(for: word.startIndex..<word.endIndex)
      let box = place(exact?.boundingBox ?? found.boundingBox)
      return [
        String(word), Double(best.confidence) * 100, Int(box.minX), Int(box.minY), Int(box.maxX), Int(box.maxY),
      ]
    }
    let arabic = best.string.unicodeScalars.contains { (0x0620...0x064A).contains($0.value) }
    return words.isEmpty ? nil : Line(words: words, box: place(found.boundingBox), arabic: arabic)
  }

  /// Vision cuts a row of a table at every wide gap. Here its parts come together again.
  private static func sameHeight(_ lines: [Line]) -> [[Line]] {
    var rows: [[Line]] = []
    for line in lines.sorted(by: { $0.box.midY < $1.box.midY }) {
      if let last = rows.last?.last, abs(last.box.midY - line.box.midY) < min(last.box.height, line.box.height) / 2 {
        rows[rows.count - 1].append(line)
      } else {
        rows.append([line])
      }
    }
    return rows.map { row in
      let fromRight = row.filter(\.arabic).count * 2 > row.count
      return row.sorted { fromRight ? $0.box.maxX > $1.box.maxX : $0.box.minX < $1.box.minX }
    }
  }

  // MARK: Scanning

  private func scan(_ result: @escaping FlutterResult) {
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    guard scanned == nil, var page = scene?.windows.first(where: \.isKeyWindow)?.rootViewController else {
      return result(FlutterError(code: "no_scanner", message: nil, details: nil))
    }
    while let above = page.presentedViewController { page = above }
    scanned = result
    let camera = VNDocumentCameraViewController()
    camera.delegate = self
    page.present(camera, animated: true)
  }

  private func finish(_ camera: UIViewController, _ value: Any?) {
    camera.dismiss(animated: true)
    scanned?(value)
    scanned = nil
  }

  func documentCameraViewController(
    _ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan
  ) {
    finish(controller, FlutterStandardTypedData(bytes: Self.pdf(of: (0..<scan.pageCount).map(scan.imageOfPage))))
  }

  func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
    finish(controller, nil)
  }

  func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
    finish(controller, FlutterError(code: "no_scanner", message: nil, details: nil))
  }

  /// One picture on each page, as wide as A4.
  static func pdf(of photos: [UIImage]) -> Data {
    UIGraphicsPDFRenderer(bounds: .zero).pdfData { file in
      for photo in photos {
        let page = CGRect(x: 0, y: 0, width: 595, height: 595 * photo.size.height / photo.size.width)
        file.beginPage(withBounds: page, pageInfo: [:])
        let small = photo.jpegData(compressionQuality: 0.85).flatMap(UIImage.init(data:)) ?? photo
        small.draw(in: page)
      }
    }
  }
}
