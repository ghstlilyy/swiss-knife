//
//  FilosHelpers.swift
//  Filos
//
//  Created by lunginspector on 7/22/26.
//

import SwiftUI

enum FolderType {
    case normal, bundle, container
}

func getFolderType(url: URL) -> FolderType {
    let parent = url.deletingLastPathComponent().path
    
    if parent == FSPaths.appBundles {
        return .bundle
    } else if parent == FSPaths.appContainers {
        return .container
    }
    return .normal
}

// skidded from worse_query. thx forcequit 1000x!!
func getBIDFromXattr(_ url: URL) -> String? {
    // When hotd0g already granted the container root, the attribute is
    // readable directly and we can skip a per-container worse_query round-trip.
    if let bid = readBIDXattr(url), !bid.isEmpty {
        return bid
    }

    let handle = wq.grantAccess(path: url.path).1
    
    if handle > 0 {
        defer { wq.releaseHandle(handle) }
        if let bid = readBIDXattr(url), !bid.isEmpty {
            return bid
        }
    }
    return nil
}

private func readBIDXattr(_ url: URL) -> String? {
    var buf = [CChar](repeating: 0, count: 512)
    let len = getxattr(url.path, "com.apple.containermanager.identifier", &buf, 511, 0, 0)

    if len < 0 {
        // errno 93: attribute not found
        if errno != 93 && errno != 1 && errno != 2 && errno != 13 {
            print("failed to read xattr: \(String(cString: strerror(errno))) (errno \(errno))")
        }
        return nil
    }

    let bid = String(cString: buf)
    return bid.isEmpty ? nil : bid
}

enum SysBID {
    static var phone = "com.apple.mobilephone"
    static var poster = "com.apple.PosterBoard"
}
