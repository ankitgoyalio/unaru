//
//  AuthEnvironment.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/11/30.
//
//  Copyright (c) 2026 Ankit Goyal
//

import Darwin
import Foundation

/// Replaces the production boundary wiring only in the disposable process-test build.
enum AuthEnvironment {
    private static var directory: URL {
        URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
    }

    static func lockDirectory() -> URL? {
        directory
    }

    static func makeStore() -> any AuthStore {
        FileAuthStore(directory: directory)
    }

    static func makeKiteClient() -> KiteSessionClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [KiteFixture.self]
        return KiteSessionClient(session: URLSession(configuration: config))
    }

    static func openBrowser(_: URL) -> Bool {
        true
    }
}

private struct FileAuthStore: AuthStore {
    let directory: URL

    private var credentialsFile: URL {
        directory.appendingPathComponent("credentials.json")
    }

    private var tokenFile: URL {
        directory.appendingPathComponent("access-token")
    }

    func loadCredentials() throws -> ApplicationCredentials? {
        guard FileManager.default.fileExists(atPath: credentialsFile.path) else { return nil }
        return try JSONDecoder().decode(ApplicationCredentials.self, from: Data(contentsOf: credentialsFile))
    }

    func saveCredentials(_ credentials: ApplicationCredentials) throws {
        try JSONEncoder().encode(credentials).write(to: credentialsFile, options: .atomic)
    }

    func loadAccessToken() throws -> String? {
        guard FileManager.default.fileExists(atPath: tokenFile.path) else { return nil }
        return try String(contentsOf: tokenFile, encoding: .utf8)
    }

    func saveAccessToken(_ accessToken: String) throws {
        try Data(accessToken.utf8).write(to: tokenFile, options: .atomic)
    }

    func clearAccessToken() throws {
        try FileManager.default.removeItem(at: tokenFile)
    }
}

private final class KiteFixture: URLProtocol, @unchecked Sendable {
    override class func canInit(with _: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func stopLoading() {}

    override func startLoading() {
        let fixture = URL(fileURLWithPath: "kite-response.json")
        if FileManager.default.fileExists(atPath: fixture.path) {
            do {
                try respond(using: fixture)
            } catch {
                client?.urlProtocol(self, didFailWithError: error)
            }
            return
        }

        guard let url = request.url,
              (request.httpMethod == "GET" && url.path == "/user/profile") ||
              (request.httpMethod == "DELETE" && url.path == "/session/token")
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }

        // Leave the request in flight until the test has run the competing CLI.
        print("Kite fixture received request.")
        fflush(nil)
        guard readLine() != nil else {
            client?.urlProtocol(self, didFailWithError: URLError(.cancelled))
            return
        }
        respond(status: 403, body: Data(#"{"status":"error","error_type":"TokenException","message":"Invalid token"}"#.utf8), url: url)
    }

    private struct RecordedRequest: Encodable {
        let method: String
        let url: URL
        let authorization: String?
    }

    private struct FixtureResponse: Decodable {
        let status: Int
        let body: String
    }

    private func respond(using fixture: URL) throws {
        guard let url = request.url, let method = request.httpMethod else {
            throw URLError(.unsupportedURL)
        }
        let record = RecordedRequest(
            method: method,
            url: url,
            authorization: request.value(forHTTPHeaderField: "Authorization")
        )
        let log = try FileHandle(forWritingTo: URL(fileURLWithPath: "kite-requests.jsonl"))
        defer { try? log.close() }
        try log.seekToEnd()
        var line = try JSONEncoder().encode(record)
        line.append(0x0A)
        try log.write(contentsOf: line)

        let response = try JSONDecoder().decode(FixtureResponse.self, from: Data(contentsOf: fixture))
        respond(status: response.status, body: Data(response.body.utf8), url: url)
    }

    private func respond(status: Int, body: Data, url: URL) {
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
}
