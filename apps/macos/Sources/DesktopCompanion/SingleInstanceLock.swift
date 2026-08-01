import Darwin
import Foundation

final class SingleInstanceLock {
    private let descriptor: Int32

    private init(descriptor: Int32) {
        self.descriptor = descriptor
    }

    static func acquire() -> SingleInstanceLock? {
        let lockURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("desktop-companion.lock")
        let descriptor = Darwin.open(
            lockURL.path,
            O_CREAT | O_RDWR | O_CLOEXEC,
            S_IRUSR | S_IWUSR
        )
        guard descriptor >= 0 else { return nil }
        var lock = Darwin.flock()
        lock.l_start = 0
        lock.l_len = 0
        lock.l_pid = 0
        lock.l_type = Int16(F_WRLCK)
        lock.l_whence = Int16(SEEK_SET)
        let lockResult = withUnsafeMutablePointer(to: &lock) {
            Darwin.fcntl(descriptor, F_SETLK, $0)
        }
        guard lockResult != -1 else {
            Darwin.close(descriptor)
            return nil
        }
        return SingleInstanceLock(descriptor: descriptor)
    }

    deinit {
        // Closing the descriptor releases its advisory record lock.
        Darwin.close(descriptor)
    }
}
