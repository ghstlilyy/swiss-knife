//
//  PlistViewer.swift
//  Filos
//
//  Created by lunginspector on 7/25/26.
//

import SwiftUI

struct PlistViewer: View {
    @StateObject private var pmgr = PlistManager.shared
    @Environment(\.dismiss) var dismiss
    var fileURL: URL
    
    @State private var file = clearFileItem
    @State private var showErrorView = false
    
    init(_ fileURL: URL) {
        self.fileURL = fileURL
    }
    
    var body: some View {
        CompatNavigationStack {
            List {
                if showErrorView {
                    PlainAlert(title: "Failed to load plist!", symbol: "exclamationmark.triangle.fill", text: Errors.checkLogs, color: .yellow)
                } else {
                    ForEach($pmgr.plistArray) { $item in
                        ItemRow(item: $item, hierarchy: 0)
                            .environmentObject(pmgr)
                    }
                }
            }
            .navigationTitle(file.fileURL.lastPathComponent)
            .navigationBarTitleDisplayMode(.inline)
            .listStyle(.inset)
            .safeAreaInset(edge: .bottom) {
                if !pmgr.isWritable {
                    HStack {
                        Spacer()
                        Button {
                            Alertinator.shared.alert(title: "View-Only File", body: "You can only read this file.")
                        } label: {
                            Image(systemName: "lock")
                                .padding(10)
                        }
                        .foregroundStyle(Color.accentColor)
                        .padding(.trailing)
                        .ignoresSafeArea()
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Menu {
                        Button {
                            if let url = makeTemp(file.fileURL) {
                                presentShareSheet(with: url)
                            }
                        } label: {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                        Button {
                            export(as: .xml)
                        } label: {
                            Label("Export as XML", systemImage: "doc.text")
                        }
                        Button {
                            export(as: .binary)
                        } label: {
                            Label("Export as Binary", systemImage: "doc.zipper")
                        }
                        if pmgr.isWritable {
                            Divider()
                            Button {
                                convert(to: .xml)
                            } label: {
                                Label("Convert File to XML", systemImage: "arrow.triangle.2.circlepath")
                            }
                            Button {
                                convert(to: .binary)
                            } label: {
                                Label("Convert File to Binary", systemImage: "arrow.triangle.2.circlepath")
                            }
                        }
                    } label: {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .labelStyle(.iconOnly)
                    }
                }

                if pmgr.isWritable {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button {
                            Alertinator.shared.prompt(
                                title: "New key",
                                placeholder: "Key name",
                                text: ""
                            ) { name in
                                guard let name, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                                if !pmgr.addRootItem(key: name) {
                                    Alertinator.shared.alert(title: "Could not add key", body: "The key already exists or the file is not writable.")
                                }
                            }
                        } label: {
                            Label("Add Key", systemImage: "plus")
                                .labelStyle(.iconOnly)
                        }
                    }
                }
                
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        ToolbarLabel("Close", symbol: "xmark")
                    }
                }
            }
        }
        .onAppear {
            pmgr.url = fileURL
            file = getFileItem(at: fileURL)
            let res = pmgr.loadPlistItems()
            if !res {
                showErrorView = true
            }
            pmgr.isWritable = file.writable
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - Export / format (F7)

    private func export(as format: PropertyListSerialization.PropertyListFormat) {
        guard let data = pmgr.exportedData(as: format) else {
            Alertinator.shared.alert(title: "Export failed", body: "This plist could not be serialized.")
            return
        }
        let ext = format == .xml ? "plist" : "plist"
        let name = file.fileURL.deletingPathExtension().lastPathComponent
        let suffix = format == .xml ? "xml" : "binary"
        let url = swissTemporaryDirectory.appendingPathComponent("\(name)-\(suffix).\(ext)")
        do {
            try data.write(to: url)
            presentShareSheet(with: url)
        } catch {
            Alertinator.shared.alert(title: "Export failed", body: error.localizedDescription)
        }
    }

    private func convert(to format: PropertyListSerialization.PropertyListFormat) {
        if pmgr.setFormat(format) {
            Haptic.shared.play(.soft)
            Alertinator.shared.alert(
                title: "Format updated",
                body: format == .xml ? "The file is now an XML plist." : "The file is now a binary plist."
            )
        } else {
            Alertinator.shared.alert(title: "Write failed", body: "Swiss Knife could not rewrite this plist. Check access in Diagnostics.")
        }
    }
}

// no comment.
extension UIColor {
    static func hierarchyLevelColor(_ level: Int = 0) -> UIColor {
        UIColor { trait in
            let isDark = (trait.userInterfaceStyle == .dark)
            let baseColor = isDark ? UIColor.secondarySystemBackground.resolvedColor(with: trait) : UIColor.white.resolvedColor(with: trait)
            
            let clampedLevel = max(0, level)
            var factor = max(0, 1 - 0.03 * CGFloat(clampedLevel))
            if isDark {
                factor = max(0, 1 + 0.24 * CGFloat(clampedLevel))
            }

            var h: CGFloat = 0
            var s: CGFloat = 0
            var b: CGFloat = 0
            var a: CGFloat = 0

            if baseColor.getHue(&h, saturation: &s, brightness: &b, alpha: &a) {
                let newBrightness = max(0, min(1, b * factor))
                return UIColor(hue: h, saturation: s, brightness: newBrightness, alpha: a)
            }

            var r: CGFloat = 0
            var g: CGFloat = 0
            var bl: CGFloat = 0

            guard baseColor.getRed(&r, green: &g, blue: &bl, alpha: &a) else {
                return baseColor
            }

            return UIColor(red: max(0, r * factor), green: max(0, g * factor), blue: max(0, bl * factor), alpha: a)
        }
    }
}
