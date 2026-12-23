//
//  ArchiveWriter.swift
//  Digger
//
//  Thin wrapper around libarchive used by the filesystem exporter.
//  Writes ZIP or TAR.GZ archives entry by entry without loading the
//  whole tree into memory.
//

import Foundation

struct FSExportError: LocalizedError {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var errorDescription: String? { message }
}

final class ArchiveWriter {
    private var archive: OpaquePointer?
    private var buffer: UnsafeMutableRawPointer?
    private let bufferSize = 262_144

    init?(outputURL: URL, format: FSExportFormat) {
        guard let a = archive_write_new() else { return nil }
        archive = a

        switch format {
        case .zip:
            _ = archive_write_set_format_zip(a)
        case .tarGz:
            _ = archive_write_add_filter_gzip(a)
            _ = archive_write_set_format_pax_restricted(a)
        }

        var opened = false
        outputURL.withUnsafeFileSystemRepresentation { name in
            guard let name = name else { return }
            opened = archive_write_open_filename(a, name) == ARCHIVE_OK
        }

        guard opened else {
            let message = errorMessage()
            archive_write_free(a)
            archive = nil
            print("(export) failed to open archive at \(outputURL.path): \(message)")
            return nil
        }

        buffer = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 16)
    }

    deinit {
        abort()
    }

    // MARK: - Entries

    func addDirectory(_ path: String, permissions: mode_t, modificationDate: Date) throws {
        guard let entry = archive_entry_new() else {
            throw FSExportError("Could not allocate an archive entry.")
        }
        defer { archive_entry_free(entry) }

        archive_entry_set_pathname(entry, path)
        archive_entry_set_filetype(entry, UInt32(AE_IFDIR))
        archive_entry_set_perm(entry, permissions)
        archive_entry_set_mtime(entry, time_t(modificationDate.timeIntervalSince1970), 0)
        archive_entry_set_size(entry, 0)

        try writeHeader(entry)
        try endFile()
    }

    func addSymlink(_ path: String, target: String, permissions: mode_t, modificationDate: Date) throws {
        guard let entry = archive_entry_new() else {
            throw FSExportError("Could not allocate an archive entry.")
        }
        defer { archive_entry_free(entry) }

        archive_entry_set_pathname(entry, path)
        archive_entry_set_filetype(entry, UInt32(AE_IFLNK))
        archive_entry_set_perm(entry, permissions)
        archive_entry_set_mtime(entry, time_t(modificationDate.timeIntervalSince1970), 0)
        archive_entry_set_symlink(entry, target)
        archive_entry_set_size(entry, 0)

        try writeHeader(entry)
        try endFile()
    }

    func beginFile(_ path: String, size: Int64, permissions: mode_t, modificationDate: Date) throws {
        guard let entry = archive_entry_new() else {
            throw FSExportError("Could not allocate an archive entry.")
        }
        defer { archive_entry_free(entry) }

        archive_entry_set_pathname(entry, path)
        archive_entry_set_filetype(entry, UInt32(AE_IFREG))
        archive_entry_set_perm(entry, permissions)
        archive_entry_set_mtime(entry, time_t(modificationDate.timeIntervalSince1970), 0)
        archive_entry_set_size(entry, size)

        try writeHeader(entry)
    }

    /// Streams exactly `limit` bytes (at most) from `fd` into the current file entry.
    func writeFileContents(fd: Int32, limit: Int64) throws -> Int64 {
        guard let a = archive, let buf = buffer else {
            throw FSExportError("Archive is not open.")
        }

        var remaining = limit
        var total: Int64 = 0

        while remaining > 0 {
            let wanted = Int(min(Int64(bufferSize), remaining))
            let readCount = read(fd, buf, wanted)

            if readCount < 0 {
                if errno == EINTR { continue }
                throw FSExportError("Read failed: \(String(cString: strerror(errno)))")
            }
            if readCount == 0 { break }

            var offset = 0
            while offset < readCount {
                let written = archive_write_data(a, UnsafeRawPointer(buf.advanced(by: offset)), readCount - offset)
                if written <= 0 {
                    throw FSExportError("Archive write failed: \(errorMessage())")
                }
                offset += Int(written)
            }

            remaining -= Int64(readCount)
            total += Int64(readCount)
        }

        return total
    }

    func endFile() throws {
        guard let a = archive else {
            throw FSExportError("Archive is not open.")
        }
        let result = archive_write_finish_entry(a)
        if result < ARCHIVE_WARN {
            throw FSExportError("Could not finish archive entry: \(errorMessage())")
        }
    }

    func addData(_ data: Data, path: String, permissions: mode_t = mode_t(0o644), modificationDate: Date = Date()) throws {
        guard let a = archive else {
            throw FSExportError("Archive is not open.")
        }
        guard let entry = archive_entry_new() else {
            throw FSExportError("Could not allocate an archive entry.")
        }
        defer { archive_entry_free(entry) }

        archive_entry_set_pathname(entry, path)
        archive_entry_set_filetype(entry, UInt32(AE_IFREG))
        archive_entry_set_perm(entry, permissions)
        archive_entry_set_mtime(entry, time_t(modificationDate.timeIntervalSince1970), 0)
        archive_entry_set_size(entry, Int64(data.count))

        try writeHeader(entry)

        if !data.isEmpty {
            var failure: String?
            data.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return }
                let written = archive_write_data(a, base, data.count)
                if written < data.count {
                    failure = errorMessage()
                }
            }
            if let failure = failure {
                throw FSExportError("Could not write archive data: \(failure)")
            }
        }

        try endFile()
    }

    // MARK: - Lifecycle

    func finish() throws {
        guard let a = archive else { return }
        let result = archive_write_close(a)
        let message = errorMessage()
        archive_write_free(a)
        archive = nil
        buffer?.deallocate()
        buffer = nil

        if result < ARCHIVE_WARN {
            throw FSExportError("Could not close the archive: \(message)")
        }
    }

    func abort() {
        if let a = archive {
            archive_write_free(a)
        }
        archive = nil
        buffer?.deallocate()
        buffer = nil
    }

    // MARK: - Helpers

    private func writeHeader(_ entry: OpaquePointer) throws {
        guard let a = archive else {
            throw FSExportError("Archive is not open.")
        }
        let result = archive_write_header(a, entry)
        if result < ARCHIVE_WARN {
            throw FSExportError("Could not write archive header: \(errorMessage())")
        }
    }

    private func errorMessage() -> String {
        guard let a = archive, let message = archive_error_string(a) else {
            return "unknown libarchive error"
        }
        return String(cString: message)
    }
}
