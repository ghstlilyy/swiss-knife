//
//  GestaltStore.swift
//  Digger
//
//  Created by lunginspector on 8/19/26.
//

import SwiftUI

import Combine

enum MGURL {
    static let fsGestaltURL = URL(fileURLWithPath: "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches/com.apple.MobileGestalt.plist")
    static let savedGestaltURL = swissDocumentsDirectory.appendingPathComponent("OriginalGestalt.plist")
}

enum MGMsg {
    // warnings
    static let region = "Enabling this tweak may break regional laws! You could face legal action from your local jurisdiction. Use at your own risk."
    static let ipadOS = "If you're using an alphanumeric passcode, do not use this tweak at all. Do not turn off \"Show Dock In Stage Manager\" or your device will get softbricked. When this tweak is enabled, expect general instability, unusable apps, and broken device features."
    static let support = "Do not ask us for support if a tweak does not work properly. Many of these tweaks are dependent on your device or Apple's servers cooperating. Use all of these tweaks at your own risk."
    static let mgReset = "Resetting MobileGestalt involves deleting the original cache. This'll help you remove tweaks that aren't reverting, but there is a rare chance that your device will get softbricked."
    
    // info
    static let intInstall = "This will enable some internal features that were meant for Apple Internal use but were left in production iOS. This tweak may break some device functionality, including installing system apps from the App Store."
    static let intStorage = "This enables internal storage info in the Settings app. This tweak may cause issues, especially on iPadOS."
    static let spoofUseless = "Spoofing your device model may break Face ID as well as other features. This tweak won't be of any value to you as your device already supports Apple Intelligence."
    static let spoofAI = "This tweak does not enable the new Siri AI features. To download AI models, you'll need to spoof your device. Spoofing your device model may break Face ID as well as other features. If you unspoof, do not go back into the Siri section inside of Settings."
    static let subtype = "Only change your subtype if you'd like to move the Dynamic Island down to a lower position. Enable the Dynamic Island using the toggle further down this page!"
    static let regionModel = "The regulatory model number (for example A3522) is only a label used in the Legal & Regulatory screen. A custom value is cosmetic and some builds may ignore it. Changing the region code can affect the camera shutter sound, FaceTime and App Store availability."
    static let mgResetComp = "To complete the reset, you'll need to reboot your iPhone. Please do this now."
    static let revertComp = "It's recommended that you reboot so that all tweaks can revert."
    static let siriAI = "Sets the US Siri region (LL / LL/A) together with the generative-model capability. On unsupported devices this can break Face ID, Siri or system stability. A backup is kept in OriginalGestalt.plist."
    static let aiSpoof = "Spoofs ProductType, HardwareModel and CPUModel so Apple Intelligence and Siri eligibility checks see a supported device. This can temporarily break Face ID and other services. Use Revert if anything misbehaves."
    static let versionSpoof = "Writes ProductVersion and BuildVersion into MobileGestalt. Apps and system components that query MobileGestalt will see these values; OTA updates and version checks may break."
    static let storeDemo = "Sets StoreDemoMode. iOS may show demo-device messaging and change setup or retail behaviour. This is high risk; keep the original backup."
    static let parallax = "Disables the home-screen parallax effect by writing UIParallaxCapability = false. Cosmetic only."
    static let cacheExtra = "Every key here is written into CacheExtra only when you tap Apply. Editing collections is read-only; use the delete action or a plist editor. Wrong values can softbrick the device."

    // settings
    static let mgResetSavWarn = "Before you save MobileGestalt, remove all tweaks so that they don't get re-applied if you ever want to reset your actual gestalt again."
    static let hidTweakWarn = "By showing tweaks that are intentionally hidden on your specific device configuration, you may be able to enable features that could break your device or lead to data loss!"
}

enum MGKey {
    // bindings
    static let ipadosCacheEx = [
        "uKc7FPnEO++lVhHWHFlGbQ", // ipad
        "mG0AnH/Vy1veoqoLRAIgTA", // MedusaFloatingLiveAppCapability
        "UCG5MkVahJxG1YULbbd5Bg", // MedusaOverlayAppCapability
        "ZYqko/XM5zD3XBfN5RmaXA", // MedusaPinnedAppCapability
        "nVh/gwNpy7Jv1NOk00CMrw", // MedusaPIPCapability,
        "qeaj75wk3HF4DwQ8qbIi7g", // DeviceSupportsEnhancedMultitasking
    ]
    
    // hardware features
    static let island = "YlEtTtHlNesRBMal1CqRaA" // DeviceSupportsDynamicIsland
    static let AOTime = "j8/Omm6s1lsmTDFsXjsBfA" // DeviceSupportsAlwaysOnTime
    static let AOD = "2OOJf1VhaM7NxfRok3HbWQ" // DeviceSupportsAlwaysOnDisplay
    static let AODVibrancy = "ykpu7qyhqFweVMKtxNylWA" // DeviceSupportsAODVibrancy
    static let chargeLim = "37NVydb//GP/GrhuTN+exg" // DeviceSupports80ChargeLimit
    static let bootChime = "QHxt+hGLaBPbQJbXiUJX3w" // DeviceSupportsBootChime
    
    // internal
    static let intInstall = "EqrsVvjcYDdxHBiQmGhAWw" // apple-internal-install
    static let intStorage = "LBJfwOEzExRxzlAnSuI7eg" // InternalBuild
    
    // eligbility
    static let srd = "XYlJKKkj2hztRP1NWWnhlw" // ResearchFuse
    static let appIntell = "A62OafQ85EJAiiqKn4agtg" // DeviceSupportsGenerativeModelSystems
    static let regionCode = "h63QSdBCiT/z0WU6rdQv6Q" // RegionCode
    static let regionSysconfig = "yK+xavymRGZ3xWc1tb8XDg" // RegionInfoFromSysconfig
    static let regModel = "97JDvERpVwO+GHtthIh7hA" // RegulatoryModelNumber
    
    // prefs
    static let crashDet = "HCzWusHQwZDea6nNhaKndw" // DeviceSupportsCollisionSOS
    static let pwm = "6IejgN+1Fmu5/QrZFOIeNw" // DeviceSupportsPulseWidthMaximization
    static let appPencil = "yhHcB0iH0d1XzPO/CFd3ow" // DeviceSupportsApplePencil
    static let camButton = "CwvKxM2cEogD3p+HYgaW0Q" // CameraButtonCapability
    static let grapPefr = "oOV1jhJbdV3AddkcCg0AEA" // apple-graphics-performance-tier
    static let actButton = "cT44WE1EohiwRzhsZ8xEsw" // RingerButtonCapability
    static let tapToWake = "yZf3GTRMGTuwSV/lD7Cagw" // DeviceSupportsTapToWake
    
    // ipados
    static let stageMgr = "qeaj75wk3HF4DwQ8qbIi7g" // DeviceSupportsEnhancedMultitasking
    
    // lookup
    static let deviceClass = "+3Uf0Pm5F8Xy7Onyvko0vA" // DeviceClass
    static let artwork = "oPeik/9e8lQWMszEjbPzng" // ArtworkTraits
    static let prodType = "h9jDsbgj7xIVeIQ8S3/X3Q" // ProductType

    // identity / advanced (ported from Gester, MIT)
    static let hardwareModel = "oYicEKzVTz4/CxxE05pEgQ" // HardwareModel
    static let cpuModel = "5pYKlGnYYBzGvAlIU8RjEQ" // CPUModel
    static let storeDemo = "aadL+4GFBDe6DdsUD2HGGw" // StoreDemoMode
    static let version = "qNNddlUK+B/YlooNoymwgA" // ProductVersion
    static let build = "mZfUC7qo4pURNhyMHZ62RQ" // BuildVersion
    static let humanVersion = "ToLFRidm+eJGWnpw6W4Wwg" // HumanReadableProductVersionString
    static let versionExtra = "P5Go9WVVA604m7rKhbVndw" // ProductVersionExtra
    static let parallax = "UIParallaxCapability" // literal key, no hash
}

struct MGAIModelPreset: Identifiable, Equatable {
    var id: String { product.isEmpty ? "original" : product }
    let title: String
    let product: String
    let hardware: String
    let cpu: String
    let regulatory: String
}

let mgAIModelPresets: [MGAIModelPreset] = [
    MGAIModelPreset(title: "Original", product: "", hardware: "", cpu: "", regulatory: ""),
    MGAIModelPreset(title: "iPhone 15 Pro", product: "iPhone16,1", hardware: "D83AP", cpu: "t8130", regulatory: "A2848"),
    MGAIModelPreset(title: "iPhone 15 Pro Max", product: "iPhone16,2", hardware: "D84AP", cpu: "t8130", regulatory: "A2849"),
    MGAIModelPreset(title: "iPhone 16 Pro", product: "iPhone17,1", hardware: "D93AP", cpu: "t8140", regulatory: "A3083"),
    MGAIModelPreset(title: "iPhone 16 Pro Max", product: "iPhone17,2", hardware: "D94AP", cpu: "t8140", regulatory: "A3084"),
]

final class GestaltStore: ObservableObject {
    static let shared = GestaltStore()
    
    @Published var mgCurrentDict = NSMutableDictionary()
    var cacheExtra: NSMutableDictionary {
        if let mutable = mgCurrentDict["CacheExtra"] as? NSMutableDictionary {
            return mutable
        }
        // plist parsing leaves nested containers immutable; promote CacheExtra
        // once so every editor and toggle mutates the same instance.
        let mutable = NSMutableDictionary(dictionary: (mgCurrentDict["CacheExtra"] as? NSDictionary) ?? [:])
        mgCurrentDict["CacheExtra"] = mutable
        return mutable
    }
    
    init() {}
    
    // MARK: actions
    func mgPullKeys(_ keys: [String]) {
        for key in keys {
            cacheExtra.removeObject(forKey: key)
        }
    }
    
    func isEnabled(_ keys: [String], enableValue: Int = 1) -> Bool {
        let values = self.cacheExtra[keys] as? [Int] ?? []
        let testVal = self.cacheExtra[keys.first!] as? Int
        if values.allSatisfy({ $0 == testVal }) {
            return testVal == enableValue
        }
        return false
    }
    
    func strVal(forKey key: String) -> String {
        let value = self.cacheExtra[key] as? String ?? ""
        return value
    }
    
    // MARK: bindings
    func mgKeyBinding(_ keys: [String], defaultValue: Int = 0, enableValue: Int = 1) -> Binding<Bool> {
        return Binding(get: {
            if let value = self.cacheExtra[keys.first!] as? Int {
                return value == enableValue
            }
            return false
        }, set: { enabled in
            self.objectWillChange.send()
            for key in keys {
                if enabled {
                    self.cacheExtra[key] = enableValue
                } else {
                    self.cacheExtra.removeObject(forKey: key)
                }
            }
        })
    }

    /// For keys whose "enabled" state is a literal false/0 value, such as
    /// UIParallaxCapability. Turning the toggle off removes the key so the
    /// system default comes back.
    func mgDisabledBinding(_ key: String) -> Binding<Bool> {
        return Binding(get: {
            if let number = self.cacheExtra[key] as? NSNumber {
                return !number.boolValue
            }
            return false
        }, set: { disabled in
            self.objectWillChange.send()
            if disabled {
                self.cacheExtra[key] = false
            } else {
                self.cacheExtra.removeObject(forKey: key)
            }
        })
    }
    
    func mgTrollPadBinding() -> Binding<Bool> {
        return Binding(get: {
            if let value = self.cacheExtra[MGKey.ipadosCacheEx.first!] as? Int? {
                return value == 1
            }
            return false
        }, set: { enabled in
            self.objectWillChange.send()
            if self.mgSetiPadOS(enable: enabled) {
                for key in MGKey.ipadosCacheEx {
                    if enabled {
                        self.cacheExtra[key] = 1
                    } else {
                        self.cacheExtra.removeObject(forKey: key)
                    }
                }
            }
        })
    }
    
    /// Gester's "Siri AI (US region)": generative-model capability plus the
    /// US region pair in one switch. Turning it off restores the original
    /// region values from OriginalGestalt.plist when they are known.
    func mgSiriAIBinding(originalRegion: String, originalSuffix: String) -> Binding<Bool> {
        return Binding(get: {
            return self.cacheExtra[MGKey.appIntell] != nil
                && self.cacheExtra[MGKey.regionCode] as? String == "LL"
                && self.cacheExtra[MGKey.regionSysconfig] as? String == "LL/A"
        }, set: { enabled in
            self.objectWillChange.send()
            if enabled {
                self.cacheExtra[MGKey.appIntell] = 1
                self.cacheExtra[MGKey.regionCode] = "LL"
                self.cacheExtra[MGKey.regionSysconfig] = "LL/A"
            } else {
                if originalRegion.isEmpty {
                    self.cacheExtra.removeObject(forKey: MGKey.regionCode)
                } else {
                    self.cacheExtra[MGKey.regionCode] = originalRegion
                }
                if originalSuffix.isEmpty {
                    self.cacheExtra.removeObject(forKey: MGKey.regionSysconfig)
                } else {
                    self.cacheExtra[MGKey.regionSysconfig] = originalSuffix
                }
            }
        })
    }

    var versionSpoofSummary: String {
        let version = cacheExtra[MGKey.version] as? String ?? ""
        let build = cacheExtra[MGKey.build] as? String ?? ""
        if version.isEmpty && build.isEmpty { return "Off" }
        return "\(version.isEmpty ? "—" : version) (\(build.isEmpty ? "—" : build))"
    }

    /// Writes the ProductVersion/BuildVersion quartet the way Gester does.
    /// Empty values remove the keys instead of writing empty strings.
    func applyVersionSpoof(version: String, build: String) {
        objectWillChange.send()
        let version = version.trimmingCharacters(in: .whitespacesAndNewlines)
        let build = build.trimmingCharacters(in: .whitespacesAndNewlines)
        if version.isEmpty {
            cacheExtra.removeObject(forKey: MGKey.version)
            cacheExtra.removeObject(forKey: MGKey.humanVersion)
        } else {
            cacheExtra[MGKey.version] = version
            cacheExtra[MGKey.humanVersion] = version
        }
        if build.isEmpty {
            cacheExtra.removeObject(forKey: MGKey.build)
        } else {
            cacheExtra[MGKey.build] = build
        }
        cacheExtra.removeObject(forKey: MGKey.versionExtra)
    }

    var aiModelSummary: String {
        guard let preset = mgAIModelPresets.first(where: {
            $0.product == cacheExtra[MGKey.prodType] as? String
                && $0.hardware == cacheExtra[MGKey.hardwareModel] as? String
                && $0.cpu == cacheExtra[MGKey.cpuModel] as? String
        }), !preset.product.isEmpty else {
            return "Original"
        }
        return preset.title
    }

    /// Gester's "AI device spoof": pretend to be a device that passes the
    /// Apple Intelligence eligibility gate. An empty preset restores the
    /// original identity captured in OriginalGestalt.plist.
    func applyAIModelSpoof(_ preset: MGAIModelPreset,
                           originalProduct: String,
                           originalHardware: String,
                           originalCPU: String,
                           originalRegulatory: String) {
        objectWillChange.send()
        let restore = { (key: String, value: String) in
            if value.isEmpty {
                self.cacheExtra.removeObject(forKey: key)
            } else {
                self.cacheExtra[key] = value
            }
        }
        if preset.product.isEmpty {
            restore(MGKey.prodType, originalProduct)
            restore(MGKey.hardwareModel, originalHardware)
            restore(MGKey.cpuModel, originalCPU)
            restore(MGKey.regModel, originalRegulatory)
            cacheExtra.removeObject(forKey: MGKey.appIntell)
            return
        }
        cacheExtra[MGKey.prodType] = preset.product
        cacheExtra[MGKey.hardwareModel] = preset.hardware
        cacheExtra[MGKey.cpuModel] = preset.cpu
        if preset.regulatory.isEmpty {
            cacheExtra.removeObject(forKey: MGKey.regModel)
        } else {
            cacheExtra[MGKey.regModel] = preset.regulatory
        }
        cacheExtra[MGKey.appIntell] = 1
    }

    func mgRegionRestrictionsBinding() -> Binding<Bool> {
        return Binding<Bool>(
            get: {
                return self.cacheExtra[MGKey.regionCode] as? String == "LL" && self.cacheExtra[MGKey.regionSysconfig] as? String == "LL/A"
            },
            set: { enabled in
                self.objectWillChange.send()
                if enabled {
                    Alertinator.shared.alert(title: "Warning!", body: MGMsg.region)
                    self.cacheExtra[MGKey.regionCode] = "LL"
                    self.cacheExtra[MGKey.regionSysconfig] = "LL/A"
                } else {
                    self.cacheExtra.removeObject(forKey: MGKey.regionCode)
                    self.cacheExtra.removeObject(forKey: MGKey.regionSysconfig)
                }
            }
        )
    }
    
    // MARK: particular non-binded modifications
    // this function was, surprisingly, made by Siri AI. it works as it should, at least on my test devices, so this'll have to do until someone figures out a better way.
    func mgSetiPadOS(enable: Bool) -> Bool {
        guard let cacheData = mgCurrentDict["CacheData"] as? Data else {
            print("(mg) failed to set ipados: couldn't get cachedata")
            return false
        }
        let hexString = cacheData.map { String(format: "%02x", $0) }.joined()
        var hex = Array(hexString)
        let sliceStart = 1616
        let sliceLength = 200
        
        guard hex.count > sliceStart else {
            print("(mg) failed to set ipados: cache data is too short to contain the required slice.")
            return false
        }
        
        let end = min(hex.count, sliceStart + sliceLength)
        let slice = String(hex[sliceStart..<end])
        
        guard let regex = try? NSRegularExpression(pattern: "0+(?:5555)*([0-9a-f]{4})") else { return false }
        let nsRange = NSRange(slice.startIndex..<slice.endIndex, in: slice)
        
        var matchedOffset: Int?
        regex.enumerateMatches(in: slice, range: nsRange) { match, _, stop in
            guard let match = match,
                  let range = Range(match.range(at: 1), in: slice) else { return }
            
            let value = slice[range]
            if value.filter({ $0 != "0" }).count >= 3 {
                matchedOffset = sliceStart + slice.distance(from: slice.startIndex, to: range.lowerBound)
                stop.pointee = true
            }
        }
        
        guard let offset = matchedOffset else {
            print("(mg) failed to set ipados: target pattern not found within the specified slice.")
            return false
        }
        
        let rightOffset = offset + 13
        let leftOffset = offset - 67
        
        guard leftOffset > 0, rightOffset < hex.count - 1 else {
            print("(mg) failed to set ipados: calculated offsets are out of bounds.")
            return false
        }
        
        for position in [leftOffset, rightOffset] {
            guard ["1", "3"].contains(String(hex[position])),
                  hex[position - 1] == "0", hex[position + 1] == "0" else {
                print("(mg) failed to set ipados: validation failed at calculated offsets.")
                return false
            }
        }
        
        hex[leftOffset] = enable ? "3" : "1"
        
        let updatedHex = String(hex)
        var updatedData = Data(capacity: updatedHex.count / 2)
        
        var index = updatedHex.startIndex
        while index < updatedHex.endIndex {
            let next = updatedHex.index(index, offsetBy: 2)
            guard next <= updatedHex.endIndex,
                  let byte = UInt8(updatedHex[index..<next], radix: 16) else {
                print("(mg) failed to set ipados: failed to reconstruct data from hex string.")
                return false
            }
            updatedData.append(byte)
            index = next
        }
        
        mgCurrentDict["CacheData"] = updatedData
        return true
    }
}
