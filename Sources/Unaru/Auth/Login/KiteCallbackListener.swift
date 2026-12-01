//
//  KiteCallbackListener.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/11/30.
//
//  Copyright (c) 2026 Ankit Goyal
//

import Darwin
import Foundation

struct KiteCallbackListener {
    static let port: UInt16 = 8765
    static let path = "/kite/callback"
    static let redirectURL = "http://127.0.0.1:\(port)\(path)"

    private static let maxHeaderBytes = 8192
    private let socket: Int32

    init() throws {
        let socket = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        let bindingFailure = AuthFailure("Could not listen at \(Self.redirectURL).")
        guard socket >= 0 else { throw bindingFailure }
        do {
            var reuseAddress: Int32 = 1
            guard setsockopt(socket, SOL_SOCKET, SO_REUSEADDR, &reuseAddress, socklen_t(MemoryLayout<Int32>.size)) == 0,
                  fcntl(socket, F_SETFL, O_NONBLOCK) == 0
            else { throw bindingFailure }

            var address = sockaddr_in()
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = Self.port.bigEndian
            address.sin_addr = in_addr(s_addr: INADDR_LOOPBACK.bigEndian)
            let result = withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    bind(socket, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            guard result == 0, listen(socket, SOMAXCONN) == 0 else {
                if errno == EADDRINUSE {
                    throw AuthFailure("Port \(Self.port) is already in use. Free it and run unaru auth login again.")
                }
                throw bindingFailure
            }
        } catch {
            Darwin.close(socket)
            throw error
        }
        self.socket = socket
    }

    func close() {
        Darwin.close(socket)
    }

    func receiveRequestToken(state: String, deadline: ContinuousClock.Instant) async throws -> String? {
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            let connection = accept(socket, nil, nil)
            if connection >= 0 {
                if let token = try await handle(connection, state: state, deadline: deadline) {
                    return token
                }
            } else if errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR || errno == ECONNABORTED {
                try await pause(until: deadline)
            } else {
                return nil
            }
        }
        return nil
    }

    private func handle(_ connection: Int32, state: String, deadline: ContinuousClock.Instant) async throws -> String? {
        defer { Darwin.close(connection) }
        var noSignal: Int32 = 1
        guard fcntl(connection, F_SETFL, O_NONBLOCK) == 0,
              setsockopt(connection, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size)) == 0
        else { return nil }

        let headerDeadline = min(deadline, ContinuousClock.now + .seconds(1))
        var bytes = Data()
        var buffer = [UInt8](repeating: 0, count: 1024)
        let endOfHeaders = Data("\r\n\r\n".utf8)
        while ContinuousClock.now < headerDeadline, bytes.count < Self.maxHeaderBytes {
            try Task.checkCancellation()
            let limit = min(buffer.count, Self.maxHeaderBytes - bytes.count)
            let count = recv(connection, &buffer, limit, 0)
            if count > 0 {
                bytes.append(contentsOf: buffer.prefix(count))
                if bytes.contains(endOfHeaders) {
                    let token = Self.requestToken(in: bytes, state: state)
                    Self.respond(connection, accepted: token != nil)
                    return token
                }
            } else if count < 0, errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR {
                try await pause(until: headerDeadline)
            } else {
                return nil
            }
        }
        return nil
    }

    private static func requestToken(in bytes: Data, state: String) -> String? {
        let startLine = bytes.prefix { $0 != 13 && $0 != 10 }
        let fields = String(decoding: startLine, as: UTF8.self).split(separator: " ")
        guard fields.count == 3, fields[0] == "GET", fields[2].starts(with: "HTTP/1."),
              fields[1].starts(with: "/"),
              let target = URLComponents(string: String(fields[1])),
              target.host == nil, target.fragment == nil
        else { return nil }

        return requestToken(in: target, state: state)
    }

    static func requestToken(inPastedURL url: String, state: String) -> String? {
        guard let target = URLComponents(string: url),
              target.scheme == "http", target.host == "127.0.0.1", target.port == Int(port),
              target.user == nil, target.password == nil, target.fragment == nil
        else { return nil }
        return requestToken(in: target, state: state)
    }

    private static func requestToken(in target: URLComponents, state: String) -> String? {
        guard target.percentEncodedPath == path, let query = target.queryItems else { return nil }
        let states = query.filter { $0.name == "state" }
        let tokens = query.filter { $0.name == "request_token" }
        guard states.count == 1, states[0].value == state,
              tokens.count == 1, let token = tokens[0].value, !token.isEmpty
        else { return nil }
        return token
    }

    private static func respond(_ connection: Int32, accepted: Bool) {
        let status = accepted ? "200 OK" : "400 Bad Request"
        let body = accepted ? "Kite sign-in callback received. Return to your terminal." :
            "This request did not match the current Kite sign-in attempt."
        let message = "HTTP/1.1 \(status)\r\nContent-Type: text/plain; charset=utf-8\r\n" +
            "Content-Length: \(body.utf8.count)\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\n" +
            "Connection: close\r\n\r\n\(body)"
        _ = message.utf8CString.withUnsafeBufferPointer {
            send(connection, $0.baseAddress, $0.count - 1, 0)
        }
    }

    private func pause(until deadline: ContinuousClock.Instant) async throws {
        try await Task.sleep(until: min(deadline, ContinuousClock.now + .milliseconds(25)), clock: .continuous)
    }
}
