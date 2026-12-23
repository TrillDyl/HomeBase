import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The pictures you chose, kept as image files in one folder. The folder is the
/// only record: when it holds no pictures, the feature does not exist.
public struct PictureFolder: Sendable {
    /// How many are laid out at once.
    public static let atOnce = 6

    public enum Problem: Error { case notAPicture, notSaved }

    private let folder: URL
    private var shownFile: URL { folder.appendingPathComponent(".shown") }

    public init(home: URL) {
        folder = home.appendingPathComponent("Pictures")
    }

    /// Oldest first.
    public var files: [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return all.filter { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) == true }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Saves a screen-sized copy, so the original can move or be deleted. The
    /// copy leaves out details such as where a photo was taken.
    @discardableResult
    public func add(_ original: URL) throws -> URL {
        guard let image = PictureFolder.load(original, longestSide: 2000) else { throw Problem.notAPicture }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = String(format: "%014.0f-%@.jpg", Date().timeIntervalSince1970 * 1000, UUID().uuidString)
        let copy = folder.appendingPathComponent(name)
        guard let out = CGImageDestinationCreateWithURL(copy as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw Problem.notSaved
        }
        CGImageDestinationAddImage(out, image, [
            kCGImageDestinationLossyCompressionQuality: 0.85,
            kCGImageDestinationBackgroundColor: CGColor(gray: 1, alpha: 1),
        ] as CFDictionary)
        guard CGImageDestinationFinalize(out) else {
            try? FileManager.default.removeItem(at: copy)
            throw Problem.notSaved
        }
        return copy
    }

    /// Reads a picture the right way up, no larger than asked.
    public static func load(_ file: URL, longestSide: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: longestSide,
        ] as CFDictionary)
    }

    // MARK: Once a day

    /// A new day starts at 4 am, so a late night does not use up the morning.
    private static func morning(_ now: Date) -> Day { Day(now.addingTimeInterval(-4 * 3600)) }

    /// True until the pictures have been shown today. Never true without any.
    public func isDue(_ now: Date = Date()) -> Bool {
        guard !files.isEmpty else { return false }
        return (try? String(contentsOf: shownFile, encoding: .utf8)) != PictureFolder.morning(now).key
    }

    public func markShown(_ now: Date = Date()) {
        try? PictureFolder.morning(now).key.write(to: shownFile, atomically: true, encoding: .utf8)
    }

    /// Which pictures to lay out. With more than fit, each day brings the next few.
    public static func choice(of count: Int, on day: Day) -> [Int] {
        guard count > atOnce else { return Array(0..<max(count, 0)) }
        let days = Int((day.date.timeIntervalSinceReferenceDate / 86_400).rounded(.down))
        let start = ((days * atOnce) % count + count) % count
        return (0..<atOnce).map { (start + $0) % count }
    }
}
