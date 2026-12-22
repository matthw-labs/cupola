import Flutter
import UIKit
import XCTest

@testable import Runner

/// `OpenedFilesChannel.read`, on the point nothing else can hold: what it
/// deletes. A copy iOS made for us goes; the person's own file never does,
/// whatever its folder is called.
///
/// Not run by CI. In `ios/`:
/// `xcodebuild test -workspace Runner.xcworkspace -scheme Runner
/// -destination 'id=<simulator>' -only-testing:RunnerTests`.
class RunnerTests: XCTestCase {
  private var folder: URL!

  override func setUpWithError() throws {
    folder = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString)
      .appendingPathComponent("Inbox")
    try FileManager.default.createDirectory(
      at: folder, withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws {
    try FileManager.default.removeItem(at: folder.deletingLastPathComponent())
  }

  private func file(_ text: String) throws -> URL {
    let url = folder.appendingPathComponent("a b.torrent")
    try Data(text.utf8).write(to: url)
    return url
  }

  func testReadsThePersonsOwnFileAndLeavesIt() throws {
    let url = try file("d4:infodee")
    let bytes = try OpenedFilesChannel.read(
      .init(url: url, isCopy: false), limit: 100)
    XCTAssertEqual(bytes, Data("d4:infodee".utf8))
    XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
  }

  func testDeletesTheCopyMadeForUs() throws {
    let url = try file("d4:infodee")
    _ = try OpenedFilesChannel.read(.init(url: url, isCopy: true), limit: 100)
    XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
  }

  func testRefusesAFilePastTheLimit() throws {
    let url = try file("d4:infodee")
    XCTAssertThrowsError(
      try OpenedFilesChannel.read(.init(url: url, isCopy: false), limit: 3))
    XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
  }
}
