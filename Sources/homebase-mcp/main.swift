import Foundation
import HomeBaseMCP

// Claude starts this and talks to it over standard input and output.
MainActor.assumeIsolated {
    // HOMEBASE_DATA points at another folder, for trying things out safely.
    let sample = ProcessInfo.processInfo.environment["HOMEBASE_DATA"].map { URL(fileURLWithPath: $0) }
    let server = Server(folder: sample ?? URL.applicationSupportDirectory.appendingPathComponent("HomeBase"))
    while let line = readLine() {
        if let reply = server.reply(to: line) {
            FileHandle.standardOutput.write(Data((reply + "\n").utf8))
        }
    }
}
