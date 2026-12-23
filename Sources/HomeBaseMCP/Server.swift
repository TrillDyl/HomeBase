import Foundation
import HomeBaseCore

/// Speaks the Model Context Protocol: one JSON-RPC message per line.
@MainActor
public final class Server {
    static let versions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
    static let instructions = """
        HomeBase is the user's personal dashboard on this Mac: a to-do list, work and personal projects \
        with their own tasks and notes, goals, sticky notes and quotes. Call get_dashboard first to see \
        what exists and to get ids. A task added to a project stays in that project. Only put it on the \
        to-do list, with do_today, when the user asks for that. Delete only what the user asked to delete.
        """

    private let folder: URL
    private var tools: Tools

    public init(folder: URL) {
        self.folder = folder
        tools = Tools(store: Store(folder: folder, setsAside: false))
    }

    /// Nil for notifications, which get no answer.
    public func reply(to line: String) -> String? {
        guard !line.allSatisfy(\.isWhitespace) else { return nil }
        guard let parsed = try? JSONSerialization.jsonObject(with: Data(line.utf8)) else {
            return encode(["id": NSNull(), "error": ["code": -32700, "message": "Not valid JSON"]])
        }
        guard let message = parsed as? [String: Any], let method = message["method"] as? String else {
            // Replies are ignored; anything else is not a request.
            if let m = parsed as? [String: Any], m["result"] != nil || m["error"] != nil { return nil }
            return encode(["id": NSNull(), "error": ["code": -32600, "message": "Not a request"]])
        }
        guard let id = message["id"] else { return nil }
        let params = message["params"] as? [String: Any] ?? [:]

        switch method {
        case "initialize":
            let asked = params["protocolVersion"] as? String ?? ""
            return encode(["id": id, "result": [
                "protocolVersion": Self.versions.contains(asked) ? asked : Self.versions[0],
                "capabilities": ["tools": [String: Any]()],
                "serverInfo": [
                    "name": "homebase", "title": "HomeBase",
                    "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev",
                ],
                "instructions": Self.instructions,
            ]])
        case "ping":
            return encode(["id": id, "result": [String: Any]()])
        case "tools/list":
            return encode(["id": id, "result": ["tools": Tools.all.map(\.listing)]])
        case "tools/call":
            guard let name = params["name"] as? String, let tool = Tools.all.first(where: { $0.name == name }) else {
                return encode(["id": id, "error": ["code": -32602, "message": "No such tool"]])
            }
            var text: String
            var failed = false
            do {
                text = Self.json(try tools.call(tool, params["arguments"] as? [String: Any] ?? [:]))
            } catch {
                text = (error as? Failure)?.message ?? error.localizedDescription
                failed = true
            }
            if let problem = tools.store.problem {
                // Start again from the file, so an unsaved change cannot appear later.
                tools = Tools(store: Store(folder: folder, setsAside: false))
                text = problem
                failed = true
            }
            return encode(["id": id, "result": ["content": [["type": "text", "text": text]], "isError": failed]])
        default:
            return encode(["id": id, "error": ["code": -32601, "message": "Unknown method"]])
        }
    }

    private func encode(_ body: [String: Any]) -> String {
        Self.json(body.merging(["jsonrpc": "2.0"]) { a, _ in a })
    }

    private static func json(_ value: Any) -> String {
        let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes])
        return data.map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }
}

struct Failure: Error {
    let message: String
    init(_ message: String) { self.message = message }
}
