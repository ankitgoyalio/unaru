// CLIFixture.swift

import Foundation
import Testing

let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

final class Workspace {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    init() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
    }

    deinit { try? FileManager.default.removeItem(at: directory) }
}

func permissions(_ url: URL) throws -> Int {
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    return try #require(attributes[.posixPermissions] as? Int)
}

private let scratch = FileManager.default.temporaryDirectory.appending(path: "Unaru-\(UUID().uuidString)")

private struct BuildFailure: Error { let log: String }
private let fixtureBuild = Result<URL, Error> {
    atexit { try? FileManager.default.removeItem(at: scratch) }
    var environment = ProcessInfo.processInfo.environment
    environment["UNARU_BUILD_AUTH_PROCESS_FIXTURE"] = "1"
    let arguments = ["swift", "build", "--product", "unaru", "--scratch-path", scratch.path,
                     "--security-path", packageRoot.appending(path: ".build/security").path,
                     "--only-use-versions-from-resolved-file"]
    func build(_ args: [String]) throws -> String {
        let result = try runCommand(URL(fileURLWithPath: "/usr/bin/env"), args, in: packageRoot,
                                    environment: environment, timeout: 600)
        guard result.status == 0 else { throw BuildFailure(log: result.stderr + result.stdout) }
        return result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    _ = try build(arguments)
    return try URL(fileURLWithPath: build(arguments + ["--show-bin-path"])).appending(path: "unaru")
}

struct CLIFixture {
    static let key = "disposable-api-key"
    static let secret = "disposable-api-secret"
    static let token = "disposable-access-token"
    static let requestToken = "disposable-request-token"
    static let credentials = "KITE_API_KEY=\(key)\nKITE_API_SECRET=\(secret)\n"
    static let link = "https://kite.zerodha.com/connect/login?"

    private let workspace: Workspace
    let executable: URL
    var directory: URL { workspace.directory }
    var auth: URL { directory.appending(path: ".unaru") }
    var env: URL { auth.appending(path: ".env") }
    var tokenFile: URL { auth.appending(path: "access-token") }
    private var log: URL { directory.appending(path: "kite-requests.jsonl") }

    init() throws {
        executable = try fixtureBuild.get()
        workspace = try Workspace()
    }

    func saveCredentials(_ contents: String = credentials) throws {
        try FileManager.default.createDirectory(at: auth, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try contents.write(to: env, atomically: true, encoding: .utf8)
        try #require(chmod(env.path, 0o600) == 0)
    }

    func saveSession() throws {
        try saveCredentials()
        try Data(Self.token.utf8).write(to: tokenFile)
        try #require(chmod(tokenFile.path, 0o600) == 0)
    }

    func checkSession() throws {
        #expect(try String(contentsOf: tokenFile, encoding: .utf8) == Self.token)
        #expect(try String(contentsOf: env, encoding: .utf8) == Self.credentials)
        #expect(try permissions(auth) == 0o700)
        #expect(try permissions(env) == 0o600)
        #expect(try permissions(tokenFile) == 0o600)
    }

    func respond(_ body: Object, status: Int = 200) throws {
        let json = try JSONSerialization.data(withJSONObject: body)
        let fixture: Object = ["status": status, "body": String(decoding: json, as: UTF8.self)]
        try JSONSerialization.data(withJSONObject: fixture).write(to: directory.appending(path: "kite-response.json"))
        try Data().write(to: log)
    }

    func success(_ data: Any) throws {
        try respond(["status": "success", "data": data])
    }

    func requests() throws -> [[String: String]] {
        try Data(contentsOf: log).split(separator: 10).map {
            try JSONDecoder().decode([String: String].self, from: $0)
        }
    }

    func checkGET(_ path: String) throws {
        #expect(try requests() == [["method": "GET", "url": "https://api.kite.trade\(path)",
                                    "authorization": "token \(Self.key):\(Self.token)"]])
        try checkSession()
    }

    static func privateOutput(_ output: String, login: Bool = false) -> Bool {
        guard ![secret, token, requestToken].contains(where: output.contains) else { return false }
        return output.split(whereSeparator: \.isNewline).allSatisfy {
            (login && $0.hasPrefix(link)) || !$0.contains(key)
        }
    }

    func run(_ arguments: [String], input: FileHandle = .nullDevice) throws -> CommandResult {
        let result = try runCommand(executable, arguments, in: directory, environment: ["PATH": ""], input: input)
        #expect(Self.privateOutput(result.stdout + result.stderr))
        return result
    }

    func output(_ arguments: [String]) throws -> String {
        let result = try run(arguments)
        try #require(result.status == 0, "\(result.stderr)")
        #expect(result.stderr.isEmpty)
        return result.stdout
    }
}

extension CommandResult {
    func checkFailure(_ message: String) {
        #expect(status != 0)
        #expect(stdout.isEmpty)
        #expect(stderr.contains(message))
    }
}
