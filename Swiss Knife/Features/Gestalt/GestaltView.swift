//
//  GestaltView.swift
//  Digger
//
//  Created by lunginspector on 8/14/26.
//

import SwiftUI
import UniformTypeIdentifiers

struct MGRegionPreset: Identifiable, Hashable {
    var id: String { code }
    let code: String
    let title: String
}

let mgRegionPresets: [MGRegionPreset] = [
    MGRegionPreset(code: "LL", title: "United States (LL)"),
    MGRegionPreset(code: "US", title: "United States (US)"),
    MGRegionPreset(code: "J", title: "Japan (J)"),
    MGRegionPreset(code: "RU", title: "Russia (RU)"),
    MGRegionPreset(code: "CN", title: "China (CN)")
]

struct GestaltView: View {
    @EnvironmentObject private var mgr: DiggerManager
    @StateObject private var store = GestaltStore.shared
    @AppStorage("mgOverrideGates") private var mgOverrideGates = false
    @AppStorage("mgWriteAtomically") private var mgWriteAtomically = true
    @AppStorage("mgWriteAltMethod") private var mgWriteAltMethod = false
    @AppStorage("autoRespring") var autoRespring = false
    @AppStorage("hasShownSheet") private var hasShownSheet = false
    @Environment(\.dismiss) private var dismiss
    
    @State private var mgSubtype = 0
    @State private var mgOgSubtype = 0
    @State private var mgOgDeviceName = ""
    @State private var mgEnableDeviceName = false
    @AppStorage("mgDeviceName") private var mgDeviceName = ""
    @AppStorage("ogMachineName") private var ogMachineName = ""
    @AppStorage("showRegionTweak") private var showRegionTweak = false
    @AppStorage("showCustomKeys") private var showCustomKeys = false
    @AppStorage("mgCustKeyArray") var customKeys: [MGCustomKey] = []
    @State private var mgProductType = ""
    @State private var mgRegionPreset = "original"
    @State private var mgRegionCode = ""
    @State private var mgRegionSuffix = ""
    @State private var mgOgRegionCode = ""
    @State private var mgOgRegionSuffix = ""
    @State private var mgRegModel = ""
    @State private var mgOgRegModel = ""
    @State private var mgEnableRegModel = false
    @State private var mgAIModel = ""
    @State private var mgOgProductType = ""
    @State private var mgOgHardware = ""
    @State private var mgOgCPU = ""
    @State private var mgVersion = ""
    @State private var mgBuild = ""
    @State private var mgOgVersion = ""
    @State private var mgOgBuild = ""
    @State private var showVersionEditor = false
    @State private var showReview = false
    @State private var reviewData: Data?
    @State private var reviewChanges: [MGChange] = []
    @State private var reviewFromSheet = false
    
    @State private var showInfoSheet = false
    @State private var idiotButtonTimerComplete = false
    
    var body: some View {
            List {
                Section {
                    HStack {
                        Picker("Subtype", selection: $mgSubtype) {
                            Text("Original (\(mgOgSubtype))").tag(mgOgSubtype)
                            if isDynamIslandHD() && doubleSysVrs() < 19.0 {
                                Text("Disable Dynamic Island").tag(2436)
                            }
                            Text("iPhone 14 Pro").tag(2436)
                            Text("iPhone 14 Pro Max").tag(2796)
                            Text("iPhone 15 Pro Max").tag(2976)
                            if doubleSysVrs() >= 18.0 {
                                Text("iPhone 16 Pro").tag(2622)
                                Text("iPhone 16 Pro Max").tag(2868)
                            }
                            if doubleSysVrs() >= 26.0 {
                                Text("iPhone Air").tag(2736)
                            }
                            if doubleSysVrs() >= 27.0 {
                                Text("iPhone 18 Pro Max").tag(2670)
                            }
                            if isHomeButtonHD() {
                                Text("iPhone X Gestures").tag(2436)
                            }
                        }
                        Spacer()
                        Button {
                            Alertinator.shared.alert(title: "Subtype Info", body: MGMsg.subtype)
                        } label: {
                            Image(systemName: "info.circle")
                                .frame(width: 24, height: 22)
                        }
                        .buttonStyle(.plain)
                    }
                    Toggle("Custom Device Name", isOn: $mgEnableDeviceName)
                    if mgEnableDeviceName {
                        TextField("Device Name", text: $mgDeviceName)
                    }
                } header: {
                    HeaderLabel("Artwork", symbol: "paintbrush.pointed")
                }
                
                if !isDynamIslandHD() || !isAODHD() || !isBootChimeHD() || !isChargeLimitHD() || mgOverrideGates {
                    Section {
                        if !isDynamIslandHD() || mgOverrideGates {
                            PlainToggle("Enable Dynamic Island", minVrs: 19.0, isOn: store.mgKeyBinding([MGKey.island]))
                        }
                        if !isAODHD() || mgOverrideGates {
                            PlainToggle("Enable AOD", minVrs: 18.0, isOn: store.mgKeyBinding([MGKey.AOD, MGKey.AOTime]))
                            if store.isEnabled([MGKey.AOD]) {
                                PlainToggle("Enable AOD Vibrancy", minVrs: 18.0, isOn: store.mgKeyBinding([MGKey.AODVibrancy]))
                            }
                        }
                        if !isChargeLimitHD() || mgOverrideGates {
                            PlainToggle("Enable Charge Limit", minVrs: 17.0, isOn: store.mgKeyBinding([MGKey.chargeLim]))
                        }
                        if !isBootChimeHD() || mgOverrideGates {
                            PlainToggle("Enable Boot Chime", isOn: store.mgKeyBinding([MGKey.bootChime]))
                        }
                    } header: {
                        HeaderLabel("Hardware Features", symbol: "gearshape")
                    }
                }
                
                Section {
                    PlainToggle("Enable Internal Install", infoType: .info, infoMessage: MGMsg.intInstall, isOn: store.mgKeyBinding([MGKey.intInstall]))
                    PlainToggle("Enable Internal Storage", infoType: .info, infoMessage: MGMsg.intStorage, isOn: store.mgKeyBinding([MGKey.intStorage]))
                } header: {
                    HeaderLabel("Internal", symbol: "ant")
                }
                .disabled(store.isEnabled([MGKey.appIntell]))
                
                Section {
                    PlainToggle("Enable SRD UI", minVrs: 26.0, isOn: store.mgKeyBinding([MGKey.srd]))
                    if !isAppleIntellHD() || mgOverrideGates {
                        PlainToggle("Enable Apple Intelligence", minVrs: 18.1, isOn: store.mgKeyBinding([MGKey.appIntell]))
                            .compatibleOnChange(of: store.mgKeyBinding([MGKey.appIntell]).wrappedValue) { oldVal, newVal in
                                if newVal {
                                    store.mgPullKeys([MGKey.intStorage, MGKey.intInstall])
                                }
                            }
                    }
                    HStack(spacing: 10) {
                        Picker("Spoofing", selection: $mgProductType) {
                            Text("Default").tag(ogMachineName)
                            if ogMachineName.contains("Pad") {
                                if doubleSysVrs() >= 17.4 {
                                    Text("iPad Pro 11-inch (M4)").tag("iPad16,3")
                                    Text("iPad Pro 11-inch (M4, Cellular)").tag("iPad16,4")
                                }
                                Text("iPad Pro 11-inch (4th Gen)").tag("iPad14,3")
                                Text("iPad Pro 11-inch (4th Gen, Cellular)").tag("iPad14,4")
                            } else {
                                Text("iPhone 15 Pro").tag("iPhone16,1")
                                Text("iPhone 15 Pro Max").tag("iPhone16,2")
                                if doubleSysVrs() >= 18.0 {
                                    Text("iPhone 16").tag("iPhone17,3")
                                    Text("iPhone 16 Plus").tag("iPhone17,4")
                                    Text("iPhone 16 Pro").tag("iPhone17,1")
                                    Text("iPhone 16 Pro Max").tag("iPhone17,2")
                                }
                                if doubleSysVrs() >= 19.0 {
                                    Text("iPhone 17").tag("iPhone18,3")
                                    Text("iPhone 17 Pro").tag("iPhone18,1")
                                    Text("iPhone 17 Pro Max").tag("iPhone18,2")
                                    Text("iPhone Air").tag("iPhone18,4")
                                }
                                if doubleSysVrs() >= 27.0 {
                                    Text("iPhone 18 Pro").tag("iPhone19,2")
                                    Text("iPhone 18 Pro Max").tag("iPhone19,3")
                                    Text("iPhone Duo").tag("iPhone19,4")
                                }
                            }
                        }
                        Button {
                            Alertinator.shared.alert(title: "Device Spoofing Info", body: isAppleIntellHD() ? MGMsg.spoofUseless : MGMsg.spoofAI)
                        } label: {
                            Image(systemName: "info.circle")
                                .frame(width: 24, height: 22)
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    HeaderLabel("Eligibility", symbol: "flag")
                }

                Section {
                    PlainToggle("Enable Siri AI (US region)", infoType: .warning, infoMessage: MGMsg.siriAI, minVrs: 18.1, isOn: store.mgSiriAIBinding(originalRegion: mgOgRegionCode, originalSuffix: mgOgRegionSuffix))
                    PlainToggle("Enable Store Demo Mode", infoType: .warning, infoMessage: MGMsg.storeDemo, isOn: store.mgKeyBinding([MGKey.storeDemo]))
                    PlainToggle("Disable Parallax", infoType: .info, infoMessage: MGMsg.parallax, isOn: store.mgDisabledBinding(MGKey.parallax))
                    Button {
                        showVersionEditor = true
                    } label: {
                        HStack {
                            Text("Spoof iOS Version").foregroundStyle(.primary)
                            Spacer()
                            Text(store.versionSpoofSummary).foregroundStyle(.secondary)
                        }
                    }
                    .sheet(isPresented: $showVersionEditor) {
                        VersionSpoofSheet(version: store.strVal(forKey: MGKey.version),
                                          build: store.strVal(forKey: MGKey.build)) { version, build in
                            store.applyVersionSpoof(version: version, build: build)
                        }
                    }
                    Picker("AI Device Spoof", selection: $mgAIModel) {
                        ForEach(mgAIModelPresets) { preset in
                            Text(preset.title).tag(preset.product)
                        }
                    }
                    .compatibleOnChange(of: mgAIModel) { _, newValue in
                        guard let preset = mgAIModelPresets.first(where: { $0.product == newValue }) else { return }
                        store.applyAIModelSpoof(preset,
                                                originalProduct: mgOgProductType,
                                                originalHardware: mgOgHardware,
                                                originalCPU: mgOgCPU,
                                                originalRegulatory: mgOgRegModel)
                        mgProductType = newValue.isEmpty ? mgOgProductType : newValue
                        if !preset.regulatory.isEmpty {
                            mgRegModel = preset.regulatory
                            mgEnableRegModel = true
                        } else if mgRegModel == mgOgRegModel || preset.product.isEmpty {
                            mgRegModel = mgOgRegModel
                            mgEnableRegModel = false
                        }
                        Haptic.shared.play(.soft)
                    }
                    Picker("AI Device Spoof", selection: $mgAIModel) {
                        ForEach(mgAIModelPresets) { preset in
                            Text(preset.title).tag(preset.product)
                        }
                    }
                    NavigationLink {
                        CacheExtraView()
                    } label: {
                        Label("Edit CacheExtra", systemImage: "list.bullet.rectangle")
                    }
                } header: {
                    HeaderLabel("Advanced", symbol: "exclamationmark.shield")
                } footer: {
                    Text("Ported from Gester. Advanced tweaks are high risk: iPadOS mode patches CacheData, AI/Siri spoofing can break Face ID, Store Demo and ResearchFuse change device identity. Keep the original backup in Documents/OriginalGestalt.plist.")
                }
                
                Section {
                    Picker("Region", selection: $mgRegionPreset) {
                        Text("Original (\(mgOgRegionCode.isEmpty ? "—" : mgOgRegionCode))").tag("original")
                        ForEach(mgRegionPresets) { preset in
                            Text(preset.title).tag(preset.code)
                        }
                        Text("Custom").tag("custom")
                    }
                    if mgRegionPreset == "custom" {
                        TextField("Region Code", text: $mgRegionCode)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                        TextField("Region Suffix", text: $mgRegionSuffix)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                    } else if mgRegionPreset != "original" {
                        HStack {
                            Text("Region Suffix")
                            Spacer()
                            Text("\(mgRegionPreset)/A").foregroundStyle(.secondary)
                        }
                    }
                    Toggle("Custom Regulatory Model", isOn: $mgEnableRegModel)
                    if mgEnableRegModel {
                        TextField("Regulatory Model", text: $mgRegModel)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                    }
                    if mgRegionPreset != "original" || mgEnableRegModel {
                        Button {
                            Alertinator.shared.alert(title: "Region & Model Info", body: MGMsg.regionModel)
                        } label: {
                            Label("What does this change?", systemImage: "info.circle")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    }
                } header: {
                    HeaderLabel("Region & Model", symbol: "globe")
                } footer: {
                    Text("Region \(mgOgRegionCode.isEmpty ? "" : "(original: \(mgOgRegionCode))") affects camera shutter sound, FaceTime and App Store availability. The regulatory model is only the label shown in Legal & Regulatory.")
                }
                
                Section {
                    if !isCrashDectHD() || mgOverrideGates {
                        PlainToggle("Crash Detection", isOn: store.mgKeyBinding([MGKey.crashDet]))
                    }
                    if !isPWMHD() || mgOverrideGates {
                        PlainToggle("Pulse Width Modulation", minVrs: 19.0, isOn: store.mgKeyBinding([MGKey.pwm]))
                    }
                    if ogMachineName.contains("iPhone") || mgOverrideGates {
                        PlainToggle("Apple Pencil", isOn: store.mgKeyBinding([MGKey.appPencil]))
                    }
                    if !isCamControlHD() || mgOverrideGates {
                        PlainToggle("Camera Control", minVrs: 18.0, isOn: store.mgKeyBinding([MGKey.camButton, MGKey.grapPefr]))
                    }
                    if !isActionButtonHD() || mgOverrideGates {
                        PlainToggle("Action Button", minVrs: 17.0, isOn: store.mgKeyBinding([MGKey.actButton]))
                    }
                    if isHomeButtonHD() || mgOverrideGates {
                        PlainToggle("Tap to Wake", isOn: store.mgKeyBinding([MGKey.tapToWake]))
                    }
                } header: {
                    HeaderLabel("Preference Bundles", symbol: "gear")
                }
                
                Section {
                    if machineName().contains("iPad") || mgOverrideGates {
                        PlainToggle("Enable Stage Manager", isOn: store.mgKeyBinding([MGKey.stageMgr]))
                    }
                    if store.strVal(forKey: MGKey.deviceClass) == "iPhone" || mgOverrideGates {
                        PlainToggle("Enable iPadOS UI", infoType: .warning, infoMessage: MGMsg.ipadOS, isOn: store.mgTrollPadBinding())
                    }
                } header: {
                    HeaderLabel("iPadOS", symbol: "ipad")
                }
            }
            .navigationTitle("MobileGestalt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            mgRevert()
                        } label: {
                            Label("Revert Tweaks", systemImage: "xmark")
                        }
                        
                        Button(role: .destructive) {
                            Alertinator.shared.alert(title: "Are you sure you'd like to reset MobileGestalt?", body: MGMsg.mgReset, actionLabel: "Confirm", action: {
                                do {
                                    try fm.removeItem(at: MGURL.savedGestaltURL)
                                    try fm.removeItem(at: MGURL.fsGestaltURL)
                                    store.mgCurrentDict = NSMutableDictionary()
                                    Alertinator.shared.alert(title: "Successfully reset MobileGestalt!", body: MGMsg.mgResetComp, showCancel: false, actionLabel: "Exit App", action: { exitinator() })
                                } catch {
                                    print("(mg) failed to reset mobilegestalt: \(error.localizedDescription)")
                                    Alertinator.shared.alert(title: "Failed to reset MobileGestalt!", body: AppMsg.opFailed)
                                }
                            })
                        } label: {
                            Label("Reset Gestalt", systemImage: "trash")
                        }
                        
                        Divider()
                        
                        if showCustomKeys {
                            NavigationLink(destination: CustomKeyView()) {
                                Label("Custom Keys", systemImage: "pencil")
                            }
                            NavigationLink(destination: KeyCatalogView()) {
                                Label("Key Catalog", systemImage: "key.horizontal")
                            }
                        }

                        Divider()

                        NavigationLink(destination: SnapshotsView()) {
                            Label("Snapshots", systemImage: "clock.arrow.circlepath")
                        }
                        NavigationLink(destination: DevicePersonasView()) {
                            Label("Personas", systemImage: "person.2.badge.gearshape")
                        }
                        NavigationLink(destination: GestaltPresetsView()) {
                            Label("Recipes", systemImage: "sparkles")
                        }
                        NavigationLink(destination: WhyNotAppliedView()) {
                            Label("Why Didn't It Apply?", systemImage: "questionmark.circle")
                        }
                        
                        // tweak-specific settings
                        NavigationLink {
                            List {
                                Section {
                                    Toggle("Persist after Reboot", isOn: $mgWriteAtomically)
                                    if mgWriteAtomically {
                                        Toggle("Alternate Method", isOn: $mgWriteAltMethod)
                                    }
                                    Button("Reset Saved Gestalt", role: .destructive) {
                                        Alertinator.shared.alert(title: "Warning!", body: MGMsg.mgResetSavWarn, action: {
                                            try? fm.removeItem(at: MGURL.savedGestaltURL)
                                            let _ = mgLoadData()
                                        })
                                    }
                                } header: {
                                    HeaderLabel("Data", symbol: "loupe")
                                }
                                
                                Section {
                                    Button("Export Current Gestalt") {
                                        presentShareSheet(with: MGURL.fsGestaltURL)
                                    }
                                    Button("Export Original Gestalt") {
                                        presentShareSheet(with: MGURL.savedGestaltURL)
                                    }
                                }
                                
                                Section {
                                    PlainToggle("Show Hidden Tweaks", infoType: .warning, infoMessage: MGMsg.hidTweakWarn, isOn: $mgOverrideGates)
                                    Toggle("Show Custom Keys", isOn: $showCustomKeys)
                                }
                            }
                            .navigationTitle("Gestalt Settings")
                        } label: {
                            Label("Settings", systemImage: "gear")
                        }
                    } label: {
                        Label("Menu", systemImage: "ellipsis")
                            .labelStyle(.iconOnly)
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Apply", role: .adaptiveConfirm) {
                        if !hasShownSheet {
                            showInfoSheet = true
                        } else {
                            mgApply()
                        }
                    }
                }
            }
            .sheet(isPresented: $showInfoSheet) {
                CompatNavigationStack {
                    VStack {
                        InfoSheet(title: "Before you begin...") {
                            InfoSheetCell(title: "Important Warning!", symbol: "exclamationmark.triangle.fill", context: MGMsg.support)
                                .modifier(SectionPlatter())
                            InfoSheetCell(title: "Apple Intelligence (Classic)", symbol: "apple.intelligence", context: MGMsg.spoofAI)
                            InfoSheetCell(title: "iPadOS UI", symbol: "ipad", context: MGMsg.ipadOS)
                            InfoSheetCell(title: "Region Restrictions", symbol: "map", context: MGMsg.region)
                        } button: {
                            Button("Apply") {
                                showInfoSheet = false
                                hasShownSheet = true
                                idiotButtonTimerComplete = false
                                mgApply(isFromSheet: true)
                            }
                            .buttonStyle(ConfirmButtonStyle())
                            .padding(.horizontal, 30)
                            .padding(.bottom, device.userInterfaceIdiom == .pad ? 25 : 0)
                            .disabled(!idiotButtonTimerComplete)
                        }
                    }
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                            idiotButtonTimerComplete = true
                        }
                    }
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("Cancel") {
                                showInfoSheet = false
                                idiotButtonTimerComplete = false
                            }
                        }
                    }
                }
            }
            .sheet(isPresented: $showReview) {
                ApplyReviewSheet(
                    changes: reviewChanges,
                    onCancel: {
                        showReview = false
                        reviewData = nil
                        reviewChanges = []
                    },
                    onConfirm: {
                        let data = reviewData
                        showReview = false
                        reviewData = nil
                        reviewChanges = []
                        let fromSheet = reviewFromSheet
                        if let data {
                            commit(data, isFromSheet: fromSheet)
                        }
                    }
                )
            }
            .onAppear {
                store.mgCurrentDict = mgLoadData()
                let isWritable = fm.isWritableFile(atPath: MGURL.fsGestaltURL.path)
                if !isWritable {
                    let res = wq.grantAccess(path: MGURL.fsGestaltURL.deletingLastPathComponent().path)
                    if !res.0 {
                        Alertinator.shared.alert(title: "Failed to get write access to MobileGestalt!", body: "Tweaks will NOT apply. Maybe try restarting the app?")
                    }
                }
            }
    }
    
    private func mgLoadData() -> NSMutableDictionary {
        do {
            let mgData = try Data(contentsOf: MGURL.fsGestaltURL)
            if !fm.fileExists(atPath: MGURL.savedGestaltURL.path) {
                try mgData.write(to: MGURL.savedGestaltURL)
                if let locale = currentRegionCode() {
                    showRegionTweak = locale != "US"
                }
            }
            
            if let ogDict = NSDictionary(contentsOf: MGURL.savedGestaltURL),
               let ogCacheExtra = ogDict["CacheExtra"] as? NSDictionary {
                mgOgRegionCode = ogCacheExtra[MGKey.regionCode] as? String ?? ""
                mgOgRegionSuffix = ogCacheExtra[MGKey.regionSysconfig] as? String ?? ""
                mgOgRegModel = ogCacheExtra[MGKey.regModel] as? String ?? ""
                mgOgProductType = ogCacheExtra[MGKey.prodType] as? String ?? ""
                mgOgHardware = ogCacheExtra[MGKey.hardwareModel] as? String ?? ""
                mgOgCPU = ogCacheExtra[MGKey.cpuModel] as? String ?? ""
                mgOgVersion = ogCacheExtra[MGKey.version] as? String ?? ""
                mgOgBuild = ogCacheExtra[MGKey.build] as? String ?? ""
                if let ogArtwork = ogCacheExtra[MGKey.artwork] as? NSDictionary {
                    mgOgSubtype = ogArtwork["ArtworkDeviceSubType"] as? Int ?? 0
                    mgOgDeviceName = ogArtwork["ArtworkDeviceProductDescription"] as? String ?? ""
                }
            } else {
                throw "failed to get information from mobilegestalt"
            }
            
            guard let currentDict = NSMutableDictionary(contentsOf: MGURL.fsGestaltURL) else {
                throw "failed to get nsmutabledictionary from mobilegestalt"
            }
            
            if let cacheExtra = currentDict["CacheExtra"] as? NSDictionary,
               let artwork = cacheExtra[MGKey.artwork] as? NSDictionary {
                mgSubtype = artwork["ArtworkDeviceSubType"] as? Int ?? 0
                mgDeviceName = artwork["ArtworkDeviceProductDescription"] as? String ?? ""
                if mgDeviceName != mgOgDeviceName {
                    mgEnableDeviceName = true
                }
                mgProductType = cacheExtra[MGKey.prodType] as? String ?? machineName()
                mgRegModel = cacheExtra[MGKey.regModel] as? String ?? ""
                mgRegionCode = cacheExtra[MGKey.regionCode] as? String ?? ""
                mgRegionSuffix = cacheExtra[MGKey.regionSysconfig] as? String ?? ""
                mgRegionPreset = regionPreset(code: mgRegionCode, suffix: mgRegionSuffix)
                mgEnableRegModel = !mgRegModel.isEmpty && mgRegModel != mgOgRegModel
                let currentProduct = cacheExtra[MGKey.prodType] as? String ?? ""
                mgAIModel = mgAIModelPresets.contains(where: { !$0.product.isEmpty && $0.product == currentProduct }) ? currentProduct : ""
            }
            
            return currentDict
        } catch {
            print("(mg) failed to get mobilegestalt: \(error.localizedDescription)")
            Haptic.shared.play(.heavy)
            Alertinator.shared.alert(title: "Failed to get MobileGestalt!", body: "Tweaks will not work properly. Please leave this page.", showCancel: false, actionLabel: "Exit", action: { dismiss() })
        }
        
        return [:]
    }
    
    private func regionPreset(code: String, suffix: String) -> String {
        if code == mgOgRegionCode && suffix == mgOgRegionSuffix {
            return "original"
        }
        if let match = mgRegionPresets.first(where: { $0.code == code && suffix == "\($0.code)/A" }) {
            return match.code
        }
        return "custom"
    }
    
    private func applyRegion(to cacheExtra: NSMutableDictionary) {
        switch mgRegionPreset {
        case "original":
            if mgOgRegionCode.isEmpty {
                cacheExtra.removeObject(forKey: MGKey.regionCode)
            } else {
                cacheExtra[MGKey.regionCode] = mgOgRegionCode
            }
            if mgOgRegionSuffix.isEmpty {
                cacheExtra.removeObject(forKey: MGKey.regionSysconfig)
            } else {
                cacheExtra[MGKey.regionSysconfig] = mgOgRegionSuffix
            }
        case "custom":
            let code = mgRegionCode.trimmingCharacters(in: .whitespacesAndNewlines)
            let suffix = mgRegionSuffix.trimmingCharacters(in: .whitespacesAndNewlines)
            if code.isEmpty {
                cacheExtra.removeObject(forKey: MGKey.regionCode)
            } else {
                cacheExtra[MGKey.regionCode] = code
            }
            if suffix.isEmpty {
                cacheExtra.removeObject(forKey: MGKey.regionSysconfig)
            } else {
                cacheExtra[MGKey.regionSysconfig] = suffix
            }
        default:
            cacheExtra[MGKey.regionCode] = mgRegionPreset
            cacheExtra[MGKey.regionSysconfig] = "\(mgRegionPreset)/A"
        }
        
        let model = mgRegModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if mgEnableRegModel, !model.isEmpty {
            cacheExtra[MGKey.regModel] = model
        } else if mgOgRegModel.isEmpty {
            cacheExtra.removeObject(forKey: MGKey.regModel)
        } else {
            cacheExtra[MGKey.regModel] = mgOgRegModel
        }
    }
    
    private func mgApply(isFromSheet: Bool = false) {
        do {
            let mgDictToApply = store.mgCurrentDict
            
            if let cacheExtra = mgDictToApply["CacheExtra"] as? NSMutableDictionary,
               let artwork = cacheExtra[MGKey.artwork] as? NSMutableDictionary {
                artwork["ArtworkDeviceSubType"] = mgSubtype
                if mgEnableDeviceName {
                    artwork["ArtworkDeviceProductDescription"] = mgDeviceName
                }
                cacheExtra[MGKey.prodType] = mgProductType
                applyRegion(to: cacheExtra)
                for item in customKeys {
                    if item.isOn {
                        cacheExtra[item.key] = item.value
                    } else {
                        cacheExtra.removeObject(forKey: item.key)
                    }
                }
            } else {
                throw "failed to write keys to mobilegestalt!"
            }
            
            let data = try PropertyListSerialization.data(fromPropertyList: mgDictToApply, format: .binary, options: 0)
            let changes = SnapshotStore.changes(from: fm.contents(atPath: MGURL.fsGestaltURL.path), to: data)
            let critical = changes.filter { MGDanger.isCritical($0.key) }
            if !critical.isEmpty {
                reviewData = data
                reviewChanges = changes
                reviewFromSheet = isFromSheet
                showReview = true
                return
            }
            commit(data, isFromSheet: isFromSheet)
        } catch {
            print("(mg) failed to apply mobilegestalt: \(error.localizedDescription)")
            Alertinator.shared.alert(title: "Failed to apply MobileGestalt!", body: "Error: \(error.localizedDescription)")
        }
    }

    /// Captures a snapshot, writes the file and reports the result. Split out
    /// so the review sheet and the normal path behave identically.
    private func commit(_ data: Data, isFromSheet: Bool) {
        _ = SnapshotStore.shared.captureCurrent(named: "Before Apply", note: "Automatic before MobileGestalt apply", automatic: true)
        let res = mgWrite(data)
        if res {
            print("[*] successfully overwrote mobilegestalt!")
            Haptic.shared.play(.soft)
            if autoRespring || isFromSheet {
                mgr.shouldRespring = true
            } else {
                Alertinator.shared.alert(title: "Successfully appiled MobileGestalt tweaks!", body: AppMsg.applied + (store.isEnabled([MGKey.appIntell]) ? " You'll have to reboot your device if you want to use Apple Intelligence." : ""), actionLabel: "Respring", action: { mgr.shouldRespring = true })
            }
        } else {
            Alertinator.shared.alert(title: "Failed to apply MobileGestalt!", body: "Error: overwrite failed! " + AppMsg.opFailed)
        }
    }
    
    private func mgRevert() {
        do {
            guard let mgDictToApply = NSMutableDictionary(contentsOf: MGURL.savedGestaltURL) else {
                throw "failed to get mobilegestalt dict!"
            }
            
            let data = try PropertyListSerialization.data(fromPropertyList: mgDictToApply, format: .binary, options: 0)
            let res = mgWrite(data)
            
            if res {
                print("[*] successfully overwrote mobilegestalt!")
                Haptic.shared.play(.soft)
                if let dict = NSMutableDictionary(contentsOf: MGURL.savedGestaltURL) {
                    store.mgCurrentDict = dict
                }
                Alertinator.shared.alert(title: "Successfully reverted MobileGestalt tweaks!", body: MGMsg.revertComp)
            } else {
                throw "overwrite failed!"
            }
        } catch {
            print("(mg) failed to revert mobilegestalt: \(error.localizedDescription)")
            Alertinator.shared.alert(title: "Failed to revert MobileGestalt!", body: AppMsg.opFailed)
        }
    }
}

#Preview {
    ContentView()
}

/// Version spoof editor ported from Gester's "Spoof iOS version" alert.
struct VersionSpoofSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var version: String
    @State private var build: String
    var onApply: (String, String) -> Void

    init(version: String, build: String, onApply: @escaping (String, String) -> Void) {
        _version = State(initialValue: version)
        _build = State(initialValue: build)
        self.onApply = onApply
    }

    var body: some View {
        CompatNavigationStack {
            Form {
                Section("Version") {
                    TextField("Marketing version (e.g. 27.2)", text: $version)
                        .keyboardType(.numbersAndPunctuation)
                        .autocorrectionDisabled()
                    TextField("Build (e.g. 24B115)", text: $build)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                }
                Section {
                    Text(MGMsg.versionSpoof)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section {
                    Button("Remove Spoof", role: .destructive) {
                        onApply("", "")
                        dismiss()
                    }
                }
            }
            .navigationTitle("Spoof iOS Version")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        onApply(version, build)
                        dismiss()
                    }
                }
            }
        }
        .applyDiggerSheetDetents()
    }
}

