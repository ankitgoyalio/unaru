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
        let response = HTTPURLResponse(url: url, statusCode: 403, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"status":"error","error_type":"TokenException","message":"Invalid token"}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
