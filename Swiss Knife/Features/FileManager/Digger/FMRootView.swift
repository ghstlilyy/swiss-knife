//
//  FMRootView.swift
//  Digger
//
//  Created by lunginspector on 8/26/26.
//

import SwiftUI

enum FSPaths {
    static let appContainers = "/var/mobile/Containers/Data/Application"
    static var appBundles = "/var/containers/Bundle/Application"
}

enum FSURL {
    static let appContainers = URL(fileURLWithPath: FSPaths.appContainers)
    static var appBundles = URL(fileURLWithPath: FSPaths.appBundles)
    static var pluginBundles = URL(fileURLWithPath: "/var/containers/Bundle/PluginKitPlugin")
    static var sysGroup = URL(fileURLWithPath: "/var/containers/Shared/SystemGroup")
    static var configProfiles = FSURL.sysGroup.appendingPathComponent("systemgroup.com.apple.configurationprofiles/Library/ConfigurationProfiles")
    static var internalDaemons = URL(fileURLWithPath: "/var/mobile/Containers/Data/InternalDaemon")
    static var appPlugins = URL(fileURLWithPath: "/var/mobile/Containers/Data/PluginKitPlugin")
    static var appGroup = URL(fileURLWithPath: "/var/mobile/Containers/Shared/AppGroup")
    static var systemData = URL(fileURLWithPath: "/var/containers/Data/System")
    static var mobileRoot = URL(fileURLWithPath: "/var/mobile")
    static var mobileLibrary = URL(fileURLWithPath: "/var/mobile/Library")
    static var mobileMedia = URL(fileURLWithPath: "/var/mobile/Media")
    static var mobileDocuments = URL(fileURLWithPath: "/var/mobile/Documents")
    static var varRoot = URL(fileURLWithPath: "/var")
    static var varDb = URL(fileURLWithPath: "/var/db")
    static var privateEtc = URL(fileURLWithPath: "/private/etc")
    static var library = URL(fileURLWithPath: "/Library")
    static var systemLibrary = URL(fileURLWithPath: "/System/Library")
    static var root = URL(fileURLWithPath: "/")
}

struct FMRootView: View {
    @State private var showSettingsSheet = false
    @State private var showFavs = false
    @State private var showExportSheet = false
    @EnvironmentObject var mgr: DiggerManager
    
    private var rootNavBinding: Binding<Bool> {
        Binding(
            get: { !mgr.fmNavPath.isEmpty },
            set: { active in
                if !active {
                    mgr.fmNavPath.removeAll()
                }
            }
        )
    }

    var body: some View {
            List {
                Section {
                    Button {
                        showExportSheet = true
                    } label: {
                        NavigationLabel(text: "Export All Files", symbol: "archivebox", showChevron: false)
                    }
                } header: {
                    HeaderLabel("Backup", symbol: "square.and.arrow.up")
                } footer: {
                    Text("Packs everything Swiss Knife can read into a single archive you can share or copy off the device.")
                }
                
                Section {
                    Button {
                        mgr.fmNavPath.append(FMNavObj(url: FSURL.appContainers, isContainer: true, shouldGrant: false))
                    } label: {
                        NavigationLabel(text: "Data Containers")
                    }
                    Button {
                        mgr.fmNavPath.append(FMNavObj(url: FSURL.appBundles, isContainer: true, shouldGrant: false))
                    } label: {
                        NavigationLabel(text: "App Bundles")
                    }
                    Button {
                        mgr.fmNavPath.append(FMNavObj(url: FSURL.appPlugins, isContainer: true, shouldGrant: false))
                    } label: {
                        NavigationLabel(text: "Plugin Containers")
                    }
                    Button {
                        mgr.fmNavPath.append(FMNavObj(url: FSURL.pluginBundles, isContainer: true, shouldGrant: false))
                    } label: {
                        NavigationLabel(text: "Plugin Bundles")
                    }
                    Button {
                        mgr.fmNavPath.append(FMNavObj(url: FSURL.appGroup, isContainer: true, shouldGrant: false))
                    } label: {
                        NavigationLabel(text: "App Groups")
                    }
                } header: {
                    HeaderLabel("Apps", symbol: "square.grid.2x2")
                }
                
                Section {
                    Button {
                        mgr.fmNavPath.append(FMNavObj(url: FSURL.internalDaemons, isContainer: true, shouldGrant: false))
                    } label: {
                        NavigationLabel(text: "Daemon Containers")
                    }
                    Button {
                        mgr.fmNavPath.append(FMNavObj(url: FSURL.systemData, isContainer: true, shouldGrant: true))
                    } label: {
                        NavigationLabel(text: "System Containers")
                    }
                    Button {
                        mgr.fmNavPath.append(FMNavObj(url: FSURL.sysGroup, isContainer: true, shouldGrant: false))
                    } label: {
                        NavigationLabel(text: "SystemGroup Containers")
                    }
                } header: {
                    HeaderLabel("System", symbol: "gear")
                }
                
                Section {
                    Button {
                        mgr.fmNavPath.append(FMNavObj(url: FSURL.root, isContainer: true, shouldGrant: false))
                    } label: {
                        NavigationLabel(text: "/ (Root)")
                    }
                    Button {
                        mgr.fmNavPath.append(FMNavObj(url: FSURL.varRoot, isContainer: true, shouldGrant: false))
                    } label: {
                        NavigationLabel(text: "/var")
                    }
                    Button {
                        mgr.fmNavPath.append(FMNavObj(url: FSURL.mobileRoot, isContainer: true, shouldGrant: false))
                    } label: {
                        NavigationLabel(text: "/var/mobile")
                    }
                    Button {
                        mgr.fmNavPath.append(FMNavObj(url: FSURL.mobileLibrary, isContainer: true, shouldGrant: false))
                    } label: {
                        NavigationLabel(text: "/var/mobile/Library")
                    }
                    Button {
                        mgr.fmNavPath.append(FMNavObj(url: FSURL.mobileMedia, isContainer: true, shouldGrant: false))
                    } label: {
                        NavigationLabel(text: "/var/mobile/Media")
                    }
                    Button {
                        mgr.fmNavPath.append(FMNavObj(url: FSURL.mobileDocuments, isContainer: true, shouldGrant: false))
                    } label: {
                        NavigationLabel(text: "/var/mobile/Documents")
                    }
                    Button {
                        mgr.fmNavPath.append(FMNavObj(url: FSURL.varDb, isContainer: true, shouldGrant: false))
                    } label: {
                        NavigationLabel(text: "/var/db")
                    }
                    Button {
                        mgr.fmNavPath.append(FMNavObj(url: FSURL.privateEtc, isContainer: true, shouldGrant: false))
                    } label: {
                        NavigationLabel(text: "/private/etc")
                    }
                    Button {
                        mgr.fmNavPath.append(FMNavObj(url: FSURL.library, isContainer: true, shouldGrant: false))
                    } label: {
                        NavigationLabel(text: "/Library")
                    }
                    Button {
                        mgr.fmNavPath.append(FMNavObj(url: FSURL.systemLibrary, isContainer: true, shouldGrant: false))
                    } label: {
                        NavigationLabel(text: "/System/Library")
                    }
                } header: {
                    HeaderLabel("Filesystem", symbol: "internaldrive")
                } footer: {
                    Text("Roots are enumerated with hotd0g when it is available, then worse_query/pathleak, so paths hidden from the sandbox remain accessible.")
                }
            }
            .navigationTitle("File Browser")
            .background(
                NavigationLink(isActive: rootNavBinding) {
                    if let first = mgr.fmNavPath.first {
                        FMNavChain(obj: first, index: 0)
                    }
                } label: {
                    EmptyView()
                }
            )
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showSettingsSheet = true
                    } label: {
                        Label("Settings", systemImage: "gear").labelStyle(.iconOnly)
                    }
                }
                
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            showExportSheet = true
                        } label: {
                            Label("Export All Files...", systemImage: "archivebox")
                        }
                        
                        Divider()
                        
                        Button {
                            showFavs.toggle()
                        } label: {
                            Label("Favorites", systemImage: "star")
                        }
                        
                        Button {
                            Alertinator.shared.prompt(title: "Where would you like to go?", text: "", completion: { path in
                                let path = generateNavPath(path: path ?? "")
                                
                                mgr.fmNavPath.append(FMNavObj(url: URL(fileURLWithPath: path), isContainer: false, shouldGrant: true))
                            })
                        } label: {
                            Label("Go to Directory...", systemImage: "arrow.right.arrow.left")
                        }
                    } label: {
                        Label("Options", systemImage: "ellipsis").labelStyle(.iconOnly)
                    }
                }
            }
            .sheet(isPresented: $showSettingsSheet) {
                FMSettings()
            }
            .sheet(isPresented: $showFavs) {
                FavoritesSheet()
            }
            .sheet(isPresented: $showExportSheet) {
                FSExportView()
            }
    }
}

private struct FMNavChain: View {
    @EnvironmentObject private var mgr: DiggerManager
    let obj: FMNavObj
    let index: Int

    private var nextBinding: Binding<Bool> {
        Binding(
            get: { mgr.fmNavPath.count > index + 1 },
            set: { active in
                if !active, mgr.fmNavPath.count > index + 1 {
                    mgr.fmNavPath = Array(mgr.fmNavPath.prefix(index + 1))
                }
            }
        )
    }

    var body: some View {
        FileBrowserView(path: obj.url, isContainer: obj.isContainer, shouldGrant: obj.shouldGrant)
            .background(
                NavigationLink(isActive: nextBinding) {
                    if mgr.fmNavPath.count > index + 1 {
                        FMNavChain(obj: mgr.fmNavPath[index + 1], index: index + 1)
                    }
                } label: {
                    EmptyView()
                }
            )
    }
}
