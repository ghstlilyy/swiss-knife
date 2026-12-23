//
//  FileRow.swift
//  AccessiblePlus
//
//  Created by lunginspector on 5/20/26.
//

import SwiftUI

import QuickLook

struct FileRow: View {
    @EnvironmentObject var mgr: DiggerManager
    @AppStorage("hideDates") var hideDates = false
    var file: FileItem
    
    @State private var conformsMedia = false
    @State private var conformsZip = false
    @State private var viewerKind: FileViewerKind = .binary
    
    @State private var showInfo = false
    @State private var showPlistViewer = false
    @State private var showTextViewer = false
    @State private var showSQLiteViewer = false
    @State private var showHexViewer = false
    @State private var previewURL: URL?
    
    var body: some View {
        Group {
            if file.type == .file {
                Button {
                    if conformsZip {
                        let res = unzipFile(file.fileURL)
                        if res {
                            mgr.refreshFiles.toggle()
                        } else {
                            Haptic.shared.play(.heavy)
                        }
                    } else {
                        switch viewerKind {
                        case .plist:
                            showPlistViewer.toggle()
                        case .sqlite:
                            showSQLiteViewer.toggle()
                        case .text:
                            showTextViewer.toggle()
                        case .binary:
                            if conformsMedia {
                                previewURL = file.fileURL
                            } else {
                                showHexViewer.toggle()
                            }
                        }
                    }
                } label: {
                    HStack(spacing: isSolariumUI() ? 12 : 10) {
                        Image(systemName: "doc")
                            .frame(width: 20, alignment: .center)
                            .foregroundStyle(file.hidden ? .secondary : .primary)
                        
                        VStack(alignment: .leading) {
                            Text(file.name)
                                .foregroundStyle(file.hidden ? .secondary : .primary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            if !hideDates && !file.modifiedDateStr.isEmpty && file.type == .file {
                                Text(file.modifiedDateStr)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        
                        if file.type == .file {
                            Text("\(ByteCountFormatter.string(fromByteCount: Int64(file.size), countStyle: .file))")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        
                        Button {
                            showInfo.toggle()
                        } label: {
                            Image(systemName: "info.circle")
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, !hideDates && !file.modifiedDateStr.isEmpty && file.type == .file && !isSolariumUI() ? 1 : 0)
                }
            } else {
                Button {
                    mgr.fmNavPath.append(FMNavObj(url: file.destURL, isContainer: false, shouldGrant: true))
                } label: {
                    HStack(spacing: isSolariumUI() ? 12 : 10) {
                        Image(systemName: "arrow.up.right.circle")
                            .frame(width: 20, alignment: .center)
                            .foregroundStyle(file.hidden ? .secondary : .primary)
                        
                        Text(file.name)
                            .foregroundStyle(file.hidden ? .secondary : .primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        
                        Button {
                            showInfo.toggle()
                        } label: {
                            Image(systemName: "info.circle")
                        }
                        .buttonStyle(.plain)
                        Chevron()
                    }
                }
            }
        }
        .foregroundStyle(Color(.label))
        .onAppear {
            viewerKind = fileViewerKind(file.fileURL)
            conformsMedia = file.uttype.conforms(to: .image)
                || file.uttype.conforms(to: .pdf)
                || file.uttype.conforms(to: .audiovisualContent)
            if file.uttype.conforms(to: .zip) {
                conformsZip = true
            }
        }
        .sheet(isPresented: $showInfo) {
            InfoViewer(file)
        }
        .sheet(isPresented: $showPlistViewer) {
            PlistViewer(file.fileURL)
        }
        .sheet(isPresented: $showTextViewer) {
            TextViewer(file.fileURL)
        }
        .sheet(isPresented: $showSQLiteViewer) {
            SQLiteViewer(file.fileURL)
        }
        .sheet(isPresented: $showHexViewer) {
            HexViewer(file.fileURL)
        }
        .quickLookPreview($previewURL)
        // MARK: cell actions
        .contextMenu {
            Menu {
                Button {
                    previewURL = file.fileURL
                } label: {
                    Label("Quick Look", systemImage: "eye")
                }
                
                switch viewerKind {
                case .plist:
                    Button {
                        showPlistViewer.toggle()
                    } label: {
                        Label("Plist Viewer", systemImage: "tablecells")
                    }
                case .sqlite:
                    Button {
                        showSQLiteViewer.toggle()
                    } label: {
                        Label("Database Editor", systemImage: "cylinder.split.1x2")
                    }
                case .text:
                    Button {
                        showTextViewer.toggle()
                    } label: {
                        Label("Text Viewer", systemImage: "doc.plaintext")
                    }
                case .binary:
                    EmptyView()
                }
                
                Button {
                    showHexViewer.toggle()
                } label: {
                    Label("Hex Editor", systemImage: "number")
                }
            } label: {
                Label("View In...", systemImage: "doc.text.magnifyingglass")
            }
            
            Divider()
            
            Button {
                showInfo.toggle()
            } label: {
                Label("Get Info", systemImage: "info.circle")
            }
            
            Button {
                Alertinator.shared.prompt(title: "What would you like to call this item?", placeholder: file.name, completion: { result in
                    if let name = result {
                        let res = renameItem(file.fileURL, to: name)
                        if res {
                            mgr.refreshFiles.toggle()
                        } else {
                            Alertinator.shared.alert(title: "Failed to rename item!", body: Errors.checkLogs)
                        }
                    }
                })
            } label: {
                Label("Rename", systemImage: "pencil")
            }
            
            if file.type == .file {
                if conformsZip {
                    Button {
                        let res = unzipFile(file.fileURL)
                        if res {
                            mgr.refreshFiles.toggle()
                        } else {
                            Alertinator.shared.alert(title: "Failed to uncompress file!", body: Errors.checkLogs)
                        }
                    } label: {
                        Label("Uncompress", systemImage: "archivebox")
                    }
                } else {
                    Button {
                        let res = zipFile(file.fileURL)
                        if res {
                            mgr.refreshFiles.toggle()
                        } else {
                            Alertinator.shared.alert(title: "Failed to compress file!", body: Errors.checkLogs)
                        }
                    } label: {
                        Label("Compress", systemImage: "archivebox")
                    }
                }
            }
            
            if file.type == .file {
                Button {
                    let res = duplicateFile(file.fileURL)
                    if res {
                        mgr.refreshFiles.toggle()
                    } else {
                        Alertinator.shared.alert(title: "Failed to duplicate file!", body: Errors.checkLogs)
                    }
                } label: {
                    Label("Duplicate", systemImage: "plus.square.on.square")
                }
            }
            
            if mgr.isFavorited(file) {
                Button {
                    mgr.removeFavorite(file)
                } label: {
                    Label("Unfavorite", systemImage: "star.slash")
                }
            } else {
                Button {
                    mgr.addFavorite(file)
                } label: {
                    Label("Favorite", systemImage: "star")
                }
            }
            
            Divider()
            
            Button {
                let res = copyFileToClipboard(file.fileURL)
                if !res {
                    Alertinator.shared.alert(title: "Failed to copy file!", body: Errors.checkLogs)
                }
            } label: {
                Label("Copy", systemImage: "doc.on.doc")
            }
            
            Button {
                if let url = makeTemp(file.fileURL) {
                    presentShareSheet(with: url)
                }
            } label: {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            
            Divider()
            
            Button(role: .destructive) {
                do {
                    try fm.removeItem(at: file.fileURL)
                    mgr.refreshFiles.toggle()
                } catch {
                    print("(fm) failed to delete file: \(error.localizedDescription)")
                    Alertinator.shared.alert(title: "Failed to delete file!", body: Errors.checkLogs)
                }
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}
