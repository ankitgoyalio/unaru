// Command.swift

import Foundation
import os

struct CommandResult {
    let status: Int32
    let stdout: String
    let stderr: String
}

enum CommandError: Error {
    case timeout, invalidEncoding
}

private func collect(_ handle: FileHandle) -> () throws -> String {
    let buffer = OSAllocatedUnfairLock(initialState: Data())
    let done = DispatchSemaphore(value: 0)
    Thread.detachNewThread {
        let data = handle.readDataToEndOfFile()
        buffer.withLock { $0 = data }
        done.signal()
    }
    return {
        done.wait()
        guard let text = String(data: buffer.withLock({ $0 }), encoding: .utf8) else { throw CommandError.invalidEncoding }
        return text
    }
}

func runCommand(
    _ executable: URL, _ arguments: [String], in directory: URL? = nil,
    environment: [String: String]? = nil, input: FileHandle = .nullDevice,
    timeout: TimeInterval = 5
) throws -> CommandResult {
    let process = Process()
    process.executableURL = executable
    process.arguments = arguments
    process.currentDirectoryURL = directory
    process.environment = environment
    process.standardInput = input
    let output = Pipe(), errors = Pipe()
    process.standardOutput = output
    process.standardError = errors
    let done = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in done.signal() }
    try process.run()
    let stdout = collect(output.fileHandleForReading)
    let stderr = collect(errors.fileHandleForReading)
    guard done.wait(timeout: .now() + timeout) == .success else {
        kill(process.processIdentifier, SIGKILL)
        process.waitUntilExit()
        throw CommandError.timeout
    }
    return try CommandResult(status: process.terminationStatus, stdout: stdout(), stderr: stderr())
}
