import XCTest
@testable import MRunCore

final class UpdateManifestTests: XCTestCase {
    func testReleaseManifestDecodesFromVersionJSON() throws {
        let json = """
        {
          "version": "0.0.2",
          "tag": "v0.0.2",
          "releasedAt": "2026-12-30T12:00:00Z",
          "downloadURL": "https://github.com/SolidZORO/mrun/releases/download/v0.0.2/mrun_v0.0.2_macos_arm64.zip",
          "releaseURL": "https://github.com/SolidZORO/mrun/releases/tag/v0.0.2",
          "sha256": "abc123"
        }
        """

        let manifest = try JSONDecoder().decode(ReleaseManifest.self, from: Data(json.utf8))

        XCTAssertEqual(manifest.normalizedVersion, "0.0.2")
        XCTAssertEqual(manifest.download?.lastPathComponent, "mrun_v0.0.2_macos_arm64.zip")
        XCTAssertEqual(manifest.releasePage?.lastPathComponent, "v0.0.2")
        XCTAssertEqual(manifest.sha256, "abc123")
        XCTAssertNil(manifest.notes)
        XCTAssertTrue(manifest.isNewer(than: "0.0.1"))
        XCTAssertFalse(manifest.isNewer(than: "0.0.2"))
    }

    func testReleaseManifestDecodesNotes() throws {
        let json = """
        {
          "version": "0.2.0",
          "notes": "- 新增终端搜索\\n- 修复下载取消"
        }
        """
        let manifest = try JSONDecoder().decode(ReleaseManifest.self, from: Data(json.utf8))

        XCTAssertEqual(manifest.notes, "- 新增终端搜索\n- 修复下载取消")
        XCTAssertTrue(manifest.isNewer(than: "0.1.9"))
    }

    func testVersionComparisonHandlesPrefixesAndMultipleDigits() throws {
        XCTAssertGreaterThan(try XCTUnwrap(VersionNumber("v0.0.10")), try XCTUnwrap(VersionNumber("0.0.9")))
        XCTAssertGreaterThan(try XCTUnwrap(VersionNumber("0.1.0")), try XCTUnwrap(VersionNumber("0.0.99")))
        XCTAssertEqual(try XCTUnwrap(VersionNumber("v0.0.1")), try XCTUnwrap(VersionNumber("0.0.1")))
        XCTAssertGreaterThan(try XCTUnwrap(VersionNumber("0.1.0")), try XCTUnwrap(VersionNumber("0.1.0-beta.1")))
        XCTAssertNil(VersionNumber("not-a-version"))
    }

    func testAppMetadataHasPublicProjectLinks() {
        XCTAssertEqual(AppMetadata.author, "SolidZORO")
        XCTAssertEqual(AppMetadata.copyright, "© 2027 by Jason Feng")
        XCTAssertEqual(AppMetadata.githubURL.absoluteString, "https://github.com/SolidZORO/mrun")
        XCTAssertEqual(
            AppMetadata.versionManifestURL.absoluteString,
            "https://github.com/SolidZORO/mrun/releases/latest/download/version.json"
        )
    }
}
