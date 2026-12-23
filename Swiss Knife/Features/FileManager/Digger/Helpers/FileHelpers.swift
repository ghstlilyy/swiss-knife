//
//  FileHelpers.swift
//  Filos
//
//  Created by lunginspector on 7/22/26.
//

import SwiftUI
import UniformTypeIdentifiers

extension FileManager {
    func createDirectoryIfNeeded(at url: URL) throws {
        if !self.fileExists(atPath: url.path) {
            try self.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }
}

func getFileDict(_ url: URL) -> [String : Any]? {
    if let data = try? Data(contentsOf: url),
       let dict = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String : Any] {
        return dict
    }
    
    return nil
}

func getFileText(_ url: URL) -> String {
    do {
        let data = try Data(contentsOf: url)
        
        if let text = String(data: data, encoding: .utf8) {
            return text
        }
        
        return String(decoding: data, as: UTF8.self)
    } catch {
        print("(fm) failed to get text! path: \(error.localizedDescription)")
        return ""
    }
}

func makeTemp(_ fileURL: URL) -> URL? {
    do {
        let neededAccess = fileURL.startAccessingSecurityScopedResource()
        defer {
            if neededAccess {
                fileURL.stopAccessingSecurityScopedResource()
            }
        }
        
        let tempURL = swissTemporaryDirectory.appendingPathComponent("\(fileURL.lastPathComponent)")
        if fm.fileExists(atPath: tempURL.path) {
            try fm.removeItem(at: tempURL)
        }
        try fm.copyItem(at: fileURL, to: tempURL)
        return tempURL
    } catch {
        print("(fm) failed to make temp: \(error.localizedDescription)")
    }
    return nil
}

func generateNavPath(path: String) -> String {
    if !path.contains("/") || path.isEmpty {
        return ""
    }
    
    let file = getFileItem(at: URL(fileURLWithPath: path))
    
    if file.type == .folder || file.type == .symlink {
        return path
    }
    
    if file.type == .file {
        let navPath = URL(fileURLWithPath: path).deletingLastPathComponent().path
        return navPath
    }
    return ""
}

func renameItem(_ url: URL, to newName: String) -> Bool {
    do {
        let targetURL = url.deletingLastPathComponent().appendingPathComponent(newName)
        try fm.moveItem(at: url, to: targetURL)
        return true
    } catch {
        print("(fm) failed to rename item: \(error.localizedDescription)")
    }
    return false
}

func zipFile(_ url: URL) -> Bool {
    do {
        let zipDest = url
            .deletingLastPathComponent()
            .appendingPathComponent(url.lastPathComponent + ".zip")
        try Compression.shared.compress(paths: [url], outputPath: zipDest, format: .zip)
        return true
    } catch {
        print("(fm) failed to zip file: \(error.localizedDescription)")
    }
    return false
}

func unzipFile(_ url: URL) -> Bool {
    do {
        let unzipDest = url.deletingLastPathComponent()
        try fm.createDirectory(at: unzipDest, withIntermediateDirectories: true)
        try Compression.shared.extract(path: url, to: unzipDest)
        return true
    } catch {
        print("(fm) failed to uncompress file: \(error.localizedDescription)")
    }
    return false
}

func duplicateFile(_ url: URL) -> Bool {
    do {
        let targetURL = {
            if url.pathExtension == "" {
                return url
                    .deletingLastPathComponent()
                    .appendingPathComponent("\(url.deletingPathExtension().lastPathComponent)_copy")
            }
            return url
                .deletingLastPathComponent()
                .appendingPathComponent("\(url.deletingPathExtension().lastPathComponent)_copy.\(url.pathExtension)")
        }()
        let data = try Data(contentsOf: url)
        try data.write(to: targetURL)
        return true
    } catch {
        print("(fm) failed to duplicate file: \(error.localizedDescription)")
    }
    return false
}

func copyFileToClipboard(_ url: URL) -> Bool {
    do {
        guard let tempURL = makeTemp(url) else {
            throw "failed to make temp!"
        }
        let data = try Data(contentsOf: tempURL)
        let utType = UTType(filenameExtension: tempURL.pathExtension) ?? .data
        
        UIPasteboard.general.setData(data, forPasteboardType: utType.identifier)
        return true
    } catch {
        print("(fm) failed to copy file: \(error.localizedDescription)")
    }
    return false
}

func isSQLiteDatabase(_ url: URL) -> Bool {
    guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
    defer { try? handle.close() }
    let header = (try? handle.read(upToCount: 16)) ?? Data()
    return header.starts(with: Data("SQLite format 3\u{0}".utf8))
}

func conformsToPlistViewer(_ url: URL) -> Bool {
    guard let attrs = try? fm.attributesOfItem(atPath: url.path),
          let size = attrs[.size] as? NSNumber,
          size.intValue > 0,
          size.intValue <= 32 * 1024 * 1024 else {
        return false
    }
    guard let data = try? Data(contentsOf: url) else { return false }
    if data.starts(with: Data("SQLite format 3\u{0}".utf8)) { return false }
    do {
        _ = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        return true
    } catch {
        return false
    }
}

func conformsToTextViewer(_ url: URL) -> Bool {
    guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
    defer { try? handle.close() }
    let data = (try? handle.read(upToCount: 256 * 1024)) ?? Data()
    guard !data.isEmpty, !data.contains(0) else { return false }
    return String(data: data, encoding: .utf8) != nil
}

/// Which built-in editor Digger uses for a file. Detection is content based so
/// a database exported without a `.db` extension still opens in the SQLite
/// table editor.
enum FileViewerKind {
    case plist
    case sqlite
    case text
    case binary
}

func fileViewerKind(_ url: URL) -> FileViewerKind {
    if isSQLiteDatabase(url) { return .sqlite }
    if conformsToPlistViewer(url) { return .plist }
    if conformsToTextViewer(url) { return .text }
    return .binary
}
