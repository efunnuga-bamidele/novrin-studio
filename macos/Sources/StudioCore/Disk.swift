import Darwin
import Foundation

/// Knows a file again: another one under the same name, or the same one with other contents, is not it.
public struct Stamp: Codable, Equatable, Hashable, Sendable {
    // Without the disk's number: macOS gives a new one each time a disk is connected
    let number, size, seconds, nanoseconds: Int
    init(_ s: stat) {
        number = Int(s.st_ino); size = Int(s.st_size)
        seconds = s.st_mtimespec.tv_sec; nanoseconds = s.st_mtimespec.tv_nsec
    }
    /// The same file, whatever is in it now. On two disks this can be true by chance; then a file is kept that could have been replaced.
    func isSameFile(_ o: Stamp) -> Bool { number == o.number }
    /// The same contents as far as can be told: some servers give a file a new number now and then.
    func isAlike(_ o: Stamp) -> Bool { size == o.size && seconds == o.seconds && nanoseconds == o.nanoseconds }
}

/// The few things done to files, each in a way that a crash or another program cannot spoil.
public enum Disk {
    public static let partial = ".novrin-studio-partial-"

    /// Of the file itself, also behind a link.
    public static func stamp(_ url: URL) -> Stamp? {
        var s = stat()
        return stat(url.path, &s) == 0 ? Stamp(s) : nil
    }
    /// Whether anything has this name, also a link that leads nowhere.
    static func exists(_ url: URL) -> Bool { var s = stat(); return lstat(url.path, &s) == 0 }
    static func isFolder(_ url: URL) -> Bool { var s = stat(); return stat(url.path, &s) == 0 && s.st_mode & S_IFMT == S_IFDIR }

    /// Reads a plain file whole, never more than `most`.
    static func read(_ url: URL, most: Int) throws(Trouble) -> (Data, Stamp) {
        // Not waiting for the other end of a pipe
        let f = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NONBLOCK)
        guard f >= 0 else { throw errno == ENOENT || errno == ENOTDIR ? .missing : .refused(reason()) }
        defer { close(f) }
        var s = stat()
        guard fstat(f, &s) == 0 else { throw .refused(reason()) }
        guard s.st_mode & S_IFMT == S_IFREG else { throw .refused("It is not a file.") }
        guard s.st_size <= most else { throw .refused("It is larger than \(most >> 20) MB.") }
        var data = Data(count: Int(s.st_size)), done = 0
        while done < data.count {
            let from = done, count = data.count - done
            let n = data.withUnsafeMutableBytes { Darwin.read(f, $0.baseAddress! + from, count) }
            if n < 0, errno == EINTR { continue }
            if n < 0 { throw .refused(reason()) }
            if n == 0 { throw .damaged("It became shorter while it was read.") }
            done += n
        }
        return (data, Stamp(s))
    }

    /// Writes a new file, sends it to the disk and reads it back.
    static func write(_ data: Data, to url: URL, mode: mode_t = 0o644) throws(Trouble) {
        let f = Darwin.open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, mode)
        guard f >= 0 else { throw errno == EEXIST ? .taken : .refused(reason()) }
        var done = 0
        let fine = data.withUnsafeBytes { b in
            while done < b.count {
                let n = Darwin.write(f, b.baseAddress! + done, b.count - done)
                if n < 0, errno == EINTR { continue }
                if n <= 0 { return false }
                done += n
            }
            return fcntl(f, F_FULLFSYNC) == 0 || fsync(f) == 0
        }
        let why = reason()
        guard close(f) == 0, fine, (try? Data(contentsOf: url)) == data else {
            unlink(url.path)
            throw .refused(fine ? "The disk did not keep what was written." : why)
        }
    }

    /// Gives a file its name only when nothing has it.
    static func takePlace(_ a: URL, _ b: URL) throws(Trouble) {
        if renamex_np(a.path, b.path, UInt32(RENAME_EXCL)) == 0 { return }
        switch errno {
        case EEXIST: throw .taken
        case ENOTSUP, EINVAL:
            // Claim the name with an empty file, which only works when it is free; it is then replaced in one step
            let claim = Darwin.open(b.path, O_WRONLY | O_CREAT | O_EXCL, 0o644)
            guard claim >= 0 else { throw errno == EEXIST ? .taken : .refused(reason()) }
            close(claim)
            guard Darwin.rename(a.path, b.path) == 0 else {
                let why = reason()
                unlink(b.path)
                throw .refused(why)
            }
        case let code: throw .refused(reason(code))
        }
    }

    /// The disk a file is on, from its path alone: asking the disk could take long.
    static func volume(_ url: URL) -> String { let c = url.pathComponents; return c.count > 2 && c[1] == "Volumes" ? c[2] : "" }
    /// Half files that a crash left in the folder. Not those of today: another Mac may be writing them. Only the app's own: the beginning and the length of the name are its.
    static func sweep(_ folder: URL) {
        for n in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where n.hasPrefix(partial) && UUID(uuidString: String(n.dropFirst(partial.count))) != nil {
            let f = folder.appendingPathComponent(n)
            if let s = stamp(f), Date().timeIntervalSince1970 - Double(s.seconds) > 86_400 { unlink(f.path) }
        }
    }
    static func sync(_ folder: URL) {
        let f = Darwin.open(folder.path, O_RDONLY)
        if f >= 0 { fsync(f); close(f) }
    }

    static func reason(_ code: Int32 = errno) -> String {
        switch code {
        case ENOSPC, EDQUOT: "The disk is full."
        case EACCES, EPERM: "macOS does not allow it there."
        case EROFS: "This disk can only be read."
        case ENAMETOOLONG: "The name is too long."
        case ENOENT, ENOTDIR: "The folder is not there any more."
        default: String(cString: strerror(code)) + "."
        }
    }
}
