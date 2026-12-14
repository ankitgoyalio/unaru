// WizardTemplateTests.swift

import Foundation
import Testing

struct WizardTemplateTests {
    private let workspace: Workspace
    private var directory: URL { workspace.directory }
    private var env: URL { directory.appending(path: ".env") }
    private let assignment = "TOKEN='it'\\''s new'\n"

    init() throws { workspace = try Workspace() }

    private func run(_ command: String = #"if write_env TOKEN "it's new"; then exit 0; else exit 1; fi"#) throws -> CommandResult {
        let template = packageRoot.appending(path: "scripts/wizard-template.sh")
        return try runCommand(URL(fileURLWithPath: "/bin/bash"),
                              ["-c", "source \"$1\"\n" + command, "bash", template.path], in: directory,
                              environment: ["PATH": "\(directory.path):/usr/bin:/bin", "ENV_FILE": env.path])
    }

    private func checkFile(_ expected: String) throws {
        #expect(try String(contentsOf: env, encoding: .utf8) == expected)
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(files.filter { $0.hasPrefix(".env") } == [".env"])
    }

    @Test
    func replacesFileWithOwnerOnlyCopy() throws {
        let original = "KEEP=old\nTOKEN=stale\nTOKEN=duplicate\n"
        try Data(original.utf8).write(to: env)
        try #require(chmod(env.path, 0o644) == 0)
        let previous = try FileHandle(forReadingFrom: env)
        defer { try? previous.close() }
        #expect(try run().status == 0)
        #expect(try previous.readToEnd() == Data(original.utf8))
        try checkFile("KEEP=old\n" + assignment)
        #expect(try permissions(env) == 0o600)
    }

    @Test
    func createsFileAndUpsertsOnlyKey() throws {
        for _ in 0 ..< 2 {
            #expect(try run().status == 0)
            try checkFile(assignment)
            #expect(try permissions(env) == 0o600)
        }
    }

    @Test
    func rejectsDanglingAndExistingSymlinks() throws {
        let target = directory.appending(path: "target")
        try FileManager.default.createSymbolicLink(at: env, withDestinationURL: target)
        #expect(try run().status != 0)
        #expect(!FileManager.default.fileExists(atPath: target.path))
        try Data("TOKEN=old\n".utf8).write(to: target)
        #expect(try run().status != 0)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: env.path) == target.path)
        #expect(try String(contentsOf: target, encoding: .utf8) == "TOKEN=old\n")
    }

    @Test(arguments: ["grep", "mv"])
    func failedUpdatePreservesFileAndRemovesTemporaryCopy(_ tool: String) throws {
        let original = "KEEP=old\nTOKEN=old\n"
        try Data(original.utf8).write(to: env)
        let stub = directory.appending(path: tool)
        let script = tool == "grep" ? "printf 'partial output\\n'\nexit 2\n" : "exit 1\n"
        try Data(("#!/bin/bash\n" + script).utf8).write(to: stub)
        try #require(chmod(stub.path, 0o700) == 0)
        let result = try run()
        #expect(result.status != 0)
        #expect(!result.stdout.contains("wrote"))
        try checkFile(original)
    }

    @Test
    func backticksInDoubleQuotedDefaultsDoNotPrefill() throws {
        let cases: [(String, Int32, String)] = [
            ("\"plain text\"", 0, "plain text"), ("\"`example`\"", 1, ""), ("'`example`'", 0, "`example`")
        ]
        for (value, status, output) in cases {
            try Data("TOKEN=\(value)\n".utf8).write(to: env)
            let result = try run("_existing TOKEN")
            #expect(result.status == status)
            #expect(result.stdout == output)
        }
    }
}
