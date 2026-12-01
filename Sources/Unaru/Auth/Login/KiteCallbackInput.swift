//
//  KiteCallbackInput.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/12/01.
//
//  Copyright (c) 2026 Ankit Goyal
//

import Darwin
import Foundation

/// Reads hidden terminal input without the macOS canonical line length limit.
struct KiteCallbackInput {
    private static let maxURLBytes = 8192
    private let savedSettings: termios

    init() throws {
        var settings = termios()
        let unavailable = AuthFailure("Could not open the terminal callback prompt.")
        guard tcgetattr(STDIN_FILENO, &settings) == 0 else { throw unavailable }
        savedSettings = settings
        settings.c_lflag |= tcflag_t(ISIG)
        settings.c_lflag &= ~tcflag_t(ICANON | ECHO | ECHONL)
        withUnsafeMutableBytes(of: &settings.c_cc) { controls in
            controls[Int(VMIN)] = 1
            controls[Int(VTIME)] = 0
        }
        guard tcsetattr(STDIN_FILENO, TCSAFLUSH, &settings) == 0 else { throw unavailable }
    }

    func restoreTerminal() {
        var settings = savedSettings
        while tcsetattr(STDIN_FILENO, TCSAFLUSH, &settings) == -1, errno == EINTR {}
    }

    func receiveRequestToken(state: String) async throws -> String? {
        print("If the callback page can’t load, paste its full URL here and press Return. Input is hidden.")
        fflush(nil)

        var input = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
        var buffer = [UInt8](repeating: 0, count: 1024)
        var line = [UInt8]()
        var tooLong = false
        defer { _ = buffer.withUnsafeMutableBytes { memset_s($0.baseAddress!, $0.count, 0, $0.count) } }
        while true {
            try Task.checkCancellation()
            switch poll(&input, 1, 0) {
            case 0:
                try await Task.sleep(for: .milliseconds(25))
                continue
            case -1 where errno == EINTR:
                continue
            case -1:
                return nil
            default:
                break
            }

            let count = read(STDIN_FILENO, &buffer, buffer.count)
            if count == -1, errno == EINTR {
                continue
            }
            guard count > 0 else { return nil }
            for byte in buffer.prefix(count) {
                switch byte {
                case 0x04 where line.isEmpty:
                    return nil
                case 0x04, 0x0A, 0x0D:
                    if !tooLong {
                        let url = String(decoding: line, as: UTF8.self)
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        if let token = KiteCallbackListener.requestToken(inPastedURL: url, state: state) {
                            return token
                        }
                    }
                    print(tooLong ? "That URL is too long. Paste a callback URL under 8 KiB."
                        : "That URL does not match this sign-in attempt. Paste the full callback URL and press Return.")
                    fflush(nil)
                    line.removeAll(keepingCapacity: true)
                    tooLong = false
                case 0x08, 0x7F:
                    if !tooLong {
                        _ = line.popLast()
                    }
                case 0x15:
                    line.removeAll(keepingCapacity: true)
                    tooLong = false
                default:
                    if line.count < Self.maxURLBytes {
                        line.append(byte)
                    } else {
                        tooLong = true
                    }
                }
            }
        }
    }
}
