// InteractiveProcess.swift

import Darwin
import Foundation
import Testing

enum InteractionError: Error {
    case system(Int32), missingPrompt(String)
}

final class Transcript {
    private(set) var text = ""
    let handle: FileHandle

    init(_ handle: FileHandle) { self.handle = handle }

    func read(until marker: String? = nil) throws {
        let start = text.endIndex
        let deadline = ContinuousClock.now + .seconds(5)
        var buffer = [UInt8](repeating: 0, count: 4096)
        while ContinuousClock.now < deadline {
            var fd = pollfd(fd: handle.fileDescriptor, events: Int16(POLLIN), revents: 0)
            let ready = poll(&fd, 1, 100)
            if ready == 0 || (ready < 0 && errno == EINTR) { continue }
            guard ready > 0 else { throw InteractionError.system(errno) }
            let count = Darwin.read(fd.fd, &buffer, buffer.count)
            if count == 0 || (count < 0 && errno == EIO) {
                if let marker { throw InteractionError.missingPrompt(marker) }
                return
            }
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else { throw InteractionError.system(errno) }
            text += String(decoding: buffer.prefix(count), as: UTF8.self)
            if let marker, text[start...].contains(marker) { return }
        }
        throw CommandError.timeout
    }
}

final class LoginTerminal {
    private let pid: pid_t
    private var reaped = false
    let output: Transcript

    init(_ cli: CLIFixture) throws {
        var master: Int32 = -1
        let command: [String] = [cli.executable.path, "auth", "login"]
        var argv = command.map { strdup($0) }
        defer { argv.forEach { free($0) } }
        guard let executable = argv[0], !argv.contains(nil) else { throw InteractionError.system(ENOMEM) }
        argv.append(nil)
        pid = cli.directory.path.withCString { directory in
            argv.withUnsafeMutableBufferPointer { args in
                let arguments = args.baseAddress!
                let child = forkpty(&master, nil, nil, nil)
                if child == 0 {
                    if chdir(directory) == 0 { execv(executable, arguments) }
                    _exit(127)
                }
                return child
            }
        }
        guard pid > 0 else { throw InteractionError.system(errno) }
        output = Transcript(FileHandle(fileDescriptor: master, closeOnDealloc: true))
    }

    deinit {
        if !reaped {
            kill(pid, SIGKILL)
            waitpid(pid, nil, 0)
        }
    }

    func echo() throws -> Bool {
        var settings = termios()
        try #require(tcgetattr(output.handle.fileDescriptor, &settings) == 0)
        return settings.c_lflag & UInt(ECHO) != 0
    }

    func send(_ value: String) throws {
        try output.handle.write(contentsOf: Data(value.utf8))
    }

    func finish(status: Int32) throws {
        try output.read()
        var result: Int32 = 0
        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline {
            let child = waitpid(pid, &result, WNOHANG)
            if child == pid {
                reaped = true
                #expect(result == status << 8)
                #expect(CLIFixture.privateOutput(output.text, login: true))
                return
            }
            if child < 0 && errno != EINTR { throw InteractionError.system(errno) }
            usleep(10000)
        }
        throw CommandError.timeout
    }
}

final class PipedAuth {
    private let process = Process()
    private let exited = DispatchSemaphore(value: 0)
    private let input = Pipe()
    private let errors = Pipe()
    let output: Transcript

    init(_ cli: CLIFixture, command: String) throws {
        let pipe = Pipe()
        output = Transcript(pipe.fileHandleForReading)
        process.executableURL = cli.executable
        process.arguments = ["auth", command]
        process.currentDirectoryURL = cli.directory
        if command == "login" {
            process.standardInput = FileHandle.nullDevice
        } else {
            process.standardInput = input
        }
        process.standardOutput = pipe
        process.standardError = errors
        process.terminationHandler = { [exited] _ in exited.signal() }
        try process.run()
    }

    deinit {
        if process.isRunning {
            kill(process.processIdentifier, SIGKILL)
            _ = exited.wait(timeout: .now() + 5)
        }
    }

    func respond() throws {
        try input.fileHandleForWriting.write(contentsOf: Data("respond\n".utf8))
        try input.fileHandleForWriting.close()
    }

    func finish() throws -> CommandResult {
        try output.read()
        guard exited.wait(timeout: .now() + 5) == .success else { throw CommandError.timeout }
        let error = errors.fileHandleForReading.readDataToEndOfFile()
        return CommandResult(status: process.terminationStatus, stdout: output.text, stderr: String(decoding: error, as: UTF8.self))
    }
}
