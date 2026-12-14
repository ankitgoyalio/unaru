// check-live-reads.swift

import Foundation

@main
enum CheckLiveReads {
    private static func sessionMetadata() -> [Int64]? {
        let token = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".unaru/access-token")
        var info = stat()
        guard stat(token.path, &info) == 0 else { return nil }
        return [Int64(info.st_dev), Int64(bitPattern: info.st_ino), info.st_size,
                Int64(info.st_mtimespec.tv_sec), Int64(info.st_mtimespec.tv_nsec),
                Int64(info.st_ctimespec.tv_sec), Int64(info.st_ctimespec.tv_nsec)]
    }

    static func main() {
        guard CommandLine.arguments.count == 2 else {
            print("Usage: check-live-reads <release executable>")
            exit(2)
        }
        let binary = URL(fileURLWithPath: CommandLine.arguments[1])
        guard let before = sessionMetadata() else {
            print("FAIL saved session (sign in with the supplied release executable first)")
            exit(1)
        }
        var passed = true
        for contract in ReadContract.allCases {
            for json in [false, true] {
                let args = contract.arguments + (json ? ["--json"] : [])
                let label = args.joined(separator: " ")
                let reason: String
                do {
                    let result = try runCommand(binary, args, timeout: 60)
                    if result.status != 0 {
                        reason = "command exited \(result.status)"
                    } else if !result.stderr.isEmpty {
                        reason = "unexpected stderr"
                    } else if json ? contract.validJSON(result.stdout) : contract.validTable(result.stdout) {
                        print("PASS \(label)")
                        continue
                    } else {
                        reason = json ? "unexpected JSON output" : "unexpected table output"
                    }
                } catch CommandError.timeout {
                    reason = "command timed out"
                } catch CommandError.invalidEncoding {
                    reason = "output is not UTF-8"
                } catch {
                    reason = "could not run executable"
                }
                print("FAIL \(label) (\(reason))")
                passed = false
            }
        }
        let unchanged = before == sessionMetadata()
        print(unchanged ? "PASS saved session file" : "FAIL saved session file (changed or unavailable)")
        if !passed || !unchanged { exit(1) }
    }
}
