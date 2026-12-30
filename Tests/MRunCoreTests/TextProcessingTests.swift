import XCTest
@testable import MRunCore

final class TextProcessingTests: XCTestCase {
    func testANSITextStripsColorsAndNormalizesNewlines() {
        let raw = "\u{001B}[32mready\u{001B}[0m\r\n\u{001B}]0;title\u{0007}done\rnext"
        XCTAssertEqual(ANSIText.strip(raw), "ready\ndone\nnext")
    }

    func testANSITextStripDataOverload() {
        let data = Data("\u{001B}[1;31merror\u{001B}[0m".utf8)
        XCTAssertEqual(ANSIText.strip(data), "error")
    }

    func testPortConflictDetectorFindsCommonPatterns() {
        let cases: [(String, Int)] = [
            ("Error: listen EADDRINUSE: address already in use :::3000", 3000),
            ("Error: listen EADDRINUSE: address already in use 127.0.0.1:5173", 5173),
            ("Port 8080 is already in use", 8080),
            ("EADDRINUSE port 9955", 9955),
            ("\u{001B}[31mError: listen EADDRINUSE: address already in use :::4173\u{001B}[0m", 4173),
        ]

        for (text, expectedPort) in cases {
            let conflict = PortConflictDetector.detect(in: text)
            XCTAssertEqual(conflict?.port, expectedPort, "Failed for: \(text)")
            XCTAssertFalse(conflict?.line.isEmpty ?? true)
        }
    }

    func testPortConflictDetectorIgnoresUnrelatedOutput() {
        XCTAssertNil(PortConflictDetector.detect(in: "Server ready on http://localhost:3000"))
        XCTAssertNil(PortConflictDetector.detect(in: "EADDRINUSE on port 99999"))
    }
}
