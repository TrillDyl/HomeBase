import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import HomeBaseCore

final class PictureFolderTests: XCTestCase {
    private var home: URL!
    private var pictures: PictureFolder!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        pictures = PictureFolder(home: home)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: home) }

    private func makePicture(_ width: Int, _ height: Int) throws -> URL {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let file = home.appendingPathComponent("\(UUID().uuidString).png")
        let out = try XCTUnwrap(CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(out, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(out))
        return file
    }

    private func date(_ day: Int, _ hour: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour))!
    }

    func testNothingIsEverDueWithoutPictures() {
        XCTAssertTrue(pictures.files.isEmpty)
        XCTAssertFalse(pictures.isDue(date(4, 9)))
        XCTAssertFalse(FileManager.default.fileExists(atPath: home.appendingPathComponent("Pictures").path))
    }

    func testRemovingTheLastPictureTurnsItOff() throws {
        let copy = try pictures.add(makePicture(40, 30))
        XCTAssertTrue(pictures.isDue(date(4, 9)))
        try FileManager.default.removeItem(at: copy)
        XCTAssertFalse(pictures.isDue(date(4, 9)))
    }

    func testDueOnceADayFromFourInTheMorning() throws {
        try pictures.add(makePicture(40, 30))
        pictures.markShown(date(4, 9))
        XCTAssertFalse(pictures.isDue(date(4, 22)))
        XCTAssertFalse(pictures.isDue(date(5, 1)))
        XCTAssertTrue(pictures.isDue(date(5, 5)))
    }

    func testCopyIsShrunkAndOutlivesTheOriginal() throws {
        let original = try makePicture(3000, 1500)
        let copy = try pictures.add(original)
        try FileManager.default.removeItem(at: original)
        let image = try XCTUnwrap(PictureFolder.load(copy, longestSide: 5000))
        XCTAssertEqual([image.width, image.height], [2000, 1000])
        XCTAssertEqual(pictures.files.map(\.lastPathComponent), [copy.lastPathComponent])
    }

    func testOtherFilesAreRefusedAndIgnored() throws {
        let text = home.appendingPathComponent("note.jpg")
        try Data("hello".utf8).write(to: text)
        XCTAssertThrowsError(try pictures.add(text))
        XCTAssertTrue(pictures.files.isEmpty)
    }

    func testChoiceShowsAllThenRotatesDaily() {
        let day = Day(date(4, 9))
        XCTAssertEqual(PictureFolder.choice(of: 0, on: day), [])
        XCTAssertEqual(PictureFolder.choice(of: 6, on: day), [0, 1, 2, 3, 4, 5])
        let today = PictureFolder.choice(of: 14, on: day)
        let tomorrow = PictureFolder.choice(of: 14, on: day.adding(days: 1))
        XCTAssertEqual(Set(today).count, 6)
        XCTAssertTrue(Set(today).isDisjoint(with: tomorrow))
    }
}
