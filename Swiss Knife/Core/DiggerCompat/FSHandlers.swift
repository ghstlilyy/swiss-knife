//
//  FSHandlers.swift
//  Digger
//
//  Created by lunginspector on 8/19/26.
//

import Foundation
import UIKit

let fsHandlers = FSHandlers()

class FSHandlers {
    /// Kept for call-site compatibility; the strategy order now lives in
    /// AccessProvider so the browser, the container scanner and the new
    /// diagnostics probe behave identically.
    func getDirPaths(_ path: String, maxInode: Int?) -> [String] {
        let paths = access.listPaths(path, maxInode: maxInode)
        if paths.isEmpty {
            print("(fs) got no paths! something went wrong.")
        }
        return paths
    }
    
    func getContainerPath(_ containers: [String], forMatch match: String, hashOnly: Bool = false) -> String? {
        for path in containers {
            let url = URL(fileURLWithPath: path)
            if let appName = getBIDFromXattr(url) {
                if appName == match {
                    print("(fs) got match for \(match): \(url.path)")
                    if hashOnly {
                        return url.lastPathComponent
                    }
                    return url.path
                }
            }
        }
        print("(fs) failed to get container for \(match)!")
        return nil
    }
    
    func openInFilesApp(_ fileURL: URL) {
        guard var components = URLComponents(url: fileURL, resolvingAgainstBaseURL: false) else { return }
        components.scheme = "shareddocuments"
        guard let filesAppURL = components.url else { return }
        UIApplication.shared.open(filesAppURL)
    }
}
