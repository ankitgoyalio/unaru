import Darwin
import Foundation

// Setup and login must not overlap. Login could save a session for credentials
// that setup replaced while login was waiting for the callback.
struct AuthChangesLock {
    private let descriptor: Int32

    static func acquire() throws -> Self {
        let failure = AuthFailure("Could not lock Kite Connect setup and sign-in.")
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        let count = confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count)
        guard count > 0, count <= buffer.count,
              let directory = buffer.withUnsafeBufferPointer({ String(validatingCString: $0.baseAddress!) })
        else { throw failure }

        let path = URL(fileURLWithPath: directory).appendingPathComponent("io.ankitgoyal.unaru.auth.lock").path
        let descriptor = open(path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { throw failure }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            let busy = errno == EWOULDBLOCK
            close(descriptor)
            if busy {
                throw AuthFailure("Kite Connect setup or sign-in is already running. Finish it and try again.")
            }
            throw failure
        }
        return Self(descriptor: descriptor)
    }

    func release() {
        close(descriptor)
    }
}
