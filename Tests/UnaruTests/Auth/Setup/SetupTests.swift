//
//  SetupTests.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/11/30.
//
//  Copyright (c) 2026 Ankit Goyal
//

import ArgumentParser
import Foundation
import Testing
@testable import Unaru

struct SetupTests {
    @Test func savedKiteSessionBlocksCredentialReplacement() throws {
        let command = try #require(try Unaru.parseAsRoot(["auth", "setup"]) as? Auth.Setup)
        let store = MemoryAuthStore()
        let saved = ApplicationCredentials(apiKey: "old-key", apiSecret: "old-secret")
        try store.saveCredentials(saved)
        try store.saveAccessToken("saved-access")
        let terminal = TestTerminal()

        let error = try #require(throws: AuthFailure.self) {
            try command.run(store: store, terminal: terminal, confirmReplacement: {
                Issue.record("A saved Kite Session should block the replacement prompt.")
                return true
            }, guide: {
                Issue.record("A saved Kite Session should block the wizard.")
            })
        }

        #expect(Unaru.message(for: error).contains("unaru auth logout"))
        #expect(Unaru.exitCode(for: error) != .success)
        #expect(try store.loadCredentials() == saved)
        #expect(try store.loadAccessToken() == "saved-access")
    }

    @Test func decliningReplacementKeepsSavedCredentials() throws {
        let command = try #require(try Unaru.parseAsRoot(["auth", "setup"]) as? Auth.Setup)
        let store = MemoryAuthStore()
        let saved = ApplicationCredentials(apiKey: "old-key", apiSecret: "old-secret")
        try store.saveCredentials(saved)
        let terminal = TestTerminal()
        var asked = false

        try command.run(store: store, terminal: terminal, confirmReplacement: {
            asked = true
            return false
        }, guide: {
            Issue.record("Declining replacement should skip the wizard.")
        })

        #expect(asked)
        #expect(try store.loadCredentials() == saved)
        #expect(terminal.output == ["Kept the saved Kite Connect Application credentials."])
    }

    @Test(arguments: [true, false])
    func setupGuidesApplicationRegistrationAndSavesCredentials(browserOpens: Bool) throws {
        let command = try #require(try Unaru.parseAsRoot(["auth", "setup"]) as? Auth.Setup)
        let store = MemoryAuthStore()
        let terminal = TestTerminal()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }

        let launch = directory.appendingPathComponent("launch")
        for opener in ["xdg-open", "open"] {
            let executable = directory.appendingPathComponent(opener)
            let status = opener == "open" && !browserOpens ? 1 : 0
            try "#!/bin/bash\nprintf '%s %s\\n' '\(opener)' \"$1\" > \"$WIZARD_TEST_LAUNCH\"\nexit \(status)\n".write(
                to: executable, atomically: false, encoding: .utf8
            )
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        }

        let input = directory.appendingPathComponent("input")
        try "\n\n\n".write(to: input, atomically: false, encoding: .utf8)
        let guidance = Pipe()
        let process = Process()
        process.environment = ["PATH": "\(directory.path):/usr/bin:/bin", "WIZARD_TEST_LAUNCH": launch.path]
        process.standardInput = try FileHandle(forReadingFrom: input)
        process.standardOutput = guidance

        try command.run(store: store, terminal: terminal, confirmReplacement: {
            Issue.record("First-time setup should not ask to replace credentials.")
            return false
        }, guide: {
            try Auth.Setup.runWizard { arguments in
                process.executableURL = URL(fileURLWithPath: arguments[0])
                process.arguments = Array(arguments.dropFirst())
                try process.run()
                process.waitUntilExit()
                return process.terminationReason == .exit && process.terminationStatus == 0
            }
        })

        let output = String(decoding: guidance.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        #expect(try String(contentsOf: launch, encoding: .utf8) == "open https://developers.kite.trade/\n")
        #expect(output.contains("visit it manually: https://developers.kite.trade/") == !browserOpens)
        #expect(output.contains("Stage 1/3 · Sign in to Kite Connect"))
        #expect(output.contains("Stage 2/3 · Create or select a Kite Connect Application"))
        #expect(output.contains("Stage 3/3 · Get your API key and secret"))
        #expect(output.contains("Sign up"))
        #expect(output.contains("free Personal API"))
        #expect(output.contains("My Apps"))
        #expect(output.contains("Create New App"))
        #expect(output.contains("http://127.0.0.1:8765/kite/callback"))
        #expect(output.contains("existing application"))
        #expect(try store.loadCredentials() == ApplicationCredentials(apiKey: "test-key", apiSecret: "test-secret"))
        #expect(try store.loadAccessToken() == nil)
        #expect(terminal.output == ["Kite Connect Application credentials saved in ~/.unaru/.env. Run unaru auth login to sign in."])
    }
}
