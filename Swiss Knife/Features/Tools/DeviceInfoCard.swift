//
//  DeviceInfoCard.swift
//  Digger
//
//  Device summary shown at the top of the Home tab: model, iOS version and the
//  WorseQuery support window.
//

import SwiftUI
import UIKit

struct DeviceInfoCard: View {
    private let supported = isSupported()

    @State private var hotd0gStatus: Hotd0gAvailability = .checking
    @State private var showHotd0gDetails = false

    var body: some View {
        HStack(spacing: 16) {
            DevicePhoto(machine: machineName())
                .frame(width: 76, height: 158)

            VStack(alignment: .leading, spacing: 5) {
                Text(marketingName())
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Text("iOS \(UIDevice.current.systemVersion)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Spacer(minLength: 2)

                ExploitBadge(
                    name: "WorseQuery",
                    detail: "iOS 26.0 – 26.7.3 / 27.2.1",
                    color: supported ? .teal : .red,
                    symbol: supported ? "checkmark.shield.fill" : "xmark.shield.fill"
                )

                ExploitBadge(
                    name: "hotd0g",
                    detail: hotd0gDetail,
                    color: hotd0gColor,
                    symbol: hotd0gSymbol
                )

                if let cause = hotd0gCause {
                    Button {
                        showHotd0gDetails = true
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "info.circle")
                                .font(.system(size: 8))
                            Text(cause)
                                .font(.system(size: 8.5))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 7))
                        }
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        }
        .task {
            Hotd0g.shared.probe { status in
                hotd0gStatus = status
            }
        }
        .sheet(isPresented: $showHotd0gDetails) {
            Hotd0gDiagnosticsSheet(status: hotd0gStatus)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(marketingName()), iOS \(UIDevice.current.systemVersion), WorseQuery \(supported ? "supported" : "unsupported"), hotd0g \(hotd0gDetail)")
    }

    private var diagnostics: Hotd0gDiagnostics? {
        Hotd0g.shared.diagnostics()
    }

    /// One short, factual line under the badge. Unlike the badge text it names
    /// the actual blocker instead of falling back to a generic "not working".
    private var hotd0gCause: String? {
        switch hotd0gStatus {
        case .available, .disabled:
            return nil
        case .checking:
            return nil
        case .unavailable(let reason):
            if let cause = diagnostics?.blockingReason {
                return cause
            }
            if reason.contains("4097") || reason.localizedCaseInsensitiveContains("not answering") {
                return "siriactionsd did not answer (4097); reboot and retry"
            }
            if reason.localizedCaseInsensitiveContains("entitlement") {
                return "Siri entitlement missing from this signature"
            }
            return "hotd0g did not connect on this build"
        }
    }

    private var hotd0gDetail: String {
        switch hotd0gStatus {
        case .checking:
            return "checking this device…"
        case .disabled:
            return "disabled in Settings"
        case .available:
            return "active · iOS 15.0 – 27.3 RC"
        case .unavailable(let reason):
            if let diagnostics {
                if !diagnostics.siri { return "missing Siri entitlement" }
                if diagnostics.provisioning == "enterprise" { return "enterprise profile" }
                if diagnostics.machLookupDenied { return "mach-lookup denied" }
            }
            if reason.localizedCaseInsensitiveContains("entitlement") {
                return "missing Siri entitlement"
            }
            if reason.contains("4097") || reason.localizedCaseInsensitiveContains("not answering") {
                return "service not answering"
            }
            return hotd0gClaimedSupport()
                ? "not working on this build"
                : "unsupported iOS"
        }
    }

    private var hotd0gColor: Color {
        switch hotd0gStatus {
        case .available:
            return .teal
        case .unavailable:
            return .red
        case .checking, .disabled:
            return .orange
        }
    }

    private var hotd0gSymbol: String {
        switch hotd0gStatus {
        case .available:
            return "flame.fill"
        case .unavailable:
            return "xmark.circle.fill"
        case .checking:
            return "hourglass"
        case .disabled:
            return "pause.circle.fill"
        }
    }
}

private struct ExploitBadge: View {
    let name: String
    let detail: String
    let color: Color
    let symbol: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.caption2)
                .frame(width: 12)

            VStack(alignment: .leading, spacing: 0) {
                Text(name)
                    .font(.caption.weight(.semibold))
                Text(detail)
                    .font(.system(size: 9.5))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(color.opacity(0.14), in: .rect(cornerRadius: 9))
    }
}

/// Photo of the back of the device, cropped from Apple's official product
/// shots. Falls back to the vector mockup for models without artwork.
private struct DevicePhoto: View {
    let machine: String

    var body: some View {
        if let image = Self.image(for: machine) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .shadow(color: .black.opacity(0.16), radius: 6, y: 3)
                .accessibilityHidden(true)
        } else {
            DeviceMockup()
        }
    }

    static func image(for machine: String) -> UIImage? {
        guard let slug = slug(for: machine) else { return nil }
        return UIImage(named: "device-iphone-\(slug)")
    }

    static func slug(for machine: String) -> String? {
        switch machine {
        // iPhone 13 family
        case "iPhone14,2", "iPhone14,3", "iPhone14,4", "iPhone14,5":
            return "13"
        // iPhone 14 family
        case "iPhone14,7", "iPhone14,8":
            return "14"
        case "iPhone15,2", "iPhone15,3":
            return "14-pro"
        // iPhone 15 family
        case "iPhone15,4", "iPhone15,5":
            return "15"
        case "iPhone16,1", "iPhone16,2":
            return "15-pro"
        // iPhone 16 family
        case "iPhone17,3", "iPhone17,4":
            return "16"
        case "iPhone17,1", "iPhone17,2":
            return "16-pro"
        case "iPhone17,5":
            return "16e"
        // iPhone 17 family
        case "iPhone18,3":
            return "17"
        case "iPhone18,1", "iPhone18,2":
            return "17-pro"
        case "iPhone18,4":
            return "air"
        default:
            return nil
        }
    }
}

private struct Hotd0gDiagnosticsSheet: View {
    let status: Hotd0gAvailability
    @Environment(\.dismiss) private var dismiss
    @State private var diagnostics: Hotd0gDiagnostics?
    @AppStorage("hotd0gEnabled") private var hotd0gEnabled = true

    init(status: Hotd0gAvailability) {
        self.status = status
        _diagnostics = State(initialValue: Hotd0g.shared.diagnostics())
    }

    var body: some View {
        CompatNavigationStack {
            Form {
                Section("State") {
                    CompatLabeledContent("hotd0g", value: stateText)
                    if case .unavailable(let reason) = status, !reason.isEmpty {
                        Text(reason)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                if let diagnostics {
                    Section("This signature") {
                        fact("Siri entitlement", diagnostics.siri ? "present" : "missing", ok: diagnostics.siri)
                        fact("get-task-allow", diagnostics.getTaskAllow ? "present" : "missing", ok: diagnostics.getTaskAllow)
                        CompatLabeledContent("Provisioning", value: diagnostics.provisioningLabel)
                        if !diagnostics.profileName.isEmpty {
                            CompatLabeledContent("Profile", value: diagnostics.profileName)
                        }
                        if !diagnostics.teamIdentifier.isEmpty {
                            CompatLabeledContent("Team ID", value: diagnostics.teamIdentifier)
                        }
                        if !diagnostics.applicationIdentifier.isEmpty {
                            CompatLabeledContent("App ID", value: diagnostics.applicationIdentifier)
                        }
                        fact("mach-lookup", machLookupText, ok: !diagnostics.machLookupDenied && diagnostics.machLookup >= 0)
                        if let expires = diagnostics.expires {
                            CompatLabeledContent("Profile expires", value: expires.formatted(date: .abbreviated, time: .omitted))
                        }
                    }

                    Section("Reference") {
                        let debugged = diagnostics.debugged == 1 ? "attached" : (diagnostics.debugged == 0 ? "not attached" : "unknown")
                        let executable = diagnostics.jit == 1 ? "allowed" : (diagnostics.jit == 0 ? "denied" : "unknown")
                        CompatLabeledContent("Debugger", value: debugged)
                        CompatLabeledContent("Executable memory", value: executable)
                        Text("hotd0g works through XPC and does not require a debugger or JIT. These two rows are informational only; a denied executable-memory check does not explain a failed connection.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section {
                        Text("No connection attempt has been recorded yet. Leave this screen and let the probe finish, then open it again.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("How to fix it") {
                    Text("Siri entitlement: sign with a development profile that includes com.apple.developer.siri, or install through TrollStore.")
                    Text("Enterprise profiles cannot carry this entitlement. Free and App Store signatures cannot either.")
                    Text("4097 / not answering: reboot the device, make sure Shortcuts is installed, then retry.")
                    Text("mach-lookup denied: the sandbox profile on this signature blocks the VoiceShortcuts service; a different signing method is required.")
                }
                .font(.footnote)
            }
            .navigationTitle("hotd0g diagnostics")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .applyDiggerSheetDetents()
    }

    private var stateText: String {
        switch status {
        case .checking: return "checking"
        case .disabled: return "disabled in Settings"
        case .available: return "active"
        case .unavailable: return "unavailable"
        }
    }

    private var machLookupText: String {
        guard let diagnostics else { return "unknown" }
        if diagnostics.machLookup < 0 { return "unknown" }
        return diagnostics.machLookupDenied ? "denied" : "allowed"
    }

    @ViewBuilder
    private func fact(_ title: String, _ value: String, ok: Bool) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .foregroundStyle(ok ? Color.green : Color.red)
        }
    }
}

/// A small, self-contained iPhone illustration. Keeping it vector-drawn means
/// the card works for every device and does not depend on bundled product art.
private struct DeviceMockup: View {
    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height

            ZStack {
                // Chassis
                RoundedRectangle(cornerRadius: w * 0.23, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.96), Color(white: 0.72)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: w * 0.23, style: .continuous)
                            .stroke(Color.black.opacity(0.18), lineWidth: 1)
                    }

                // Screen
                RoundedRectangle(cornerRadius: w * 0.19, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.08, green: 0.30, blue: 0.68),
                                Color(red: 0.16, green: 0.60, blue: 0.86),
                                Color(red: 0.55, green: 0.86, blue: 0.92),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay {
                        // Abstract wallpaper shapes
                        Circle()
                            .fill(Color.white.opacity(0.16))
                            .frame(width: w * 0.95, height: w * 0.95)
                            .offset(x: w * 0.35, y: h * 0.26)
                        Circle()
                            .fill(Color.black.opacity(0.10))
                            .frame(width: w * 0.8, height: w * 0.8)
                            .offset(x: -w * 0.36, y: -h * 0.22)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: w * 0.19, style: .continuous))
                    .padding(3)

                // Dynamic Island
                Capsule()
                    .fill(Color.black)
                    .frame(width: w * 0.30, height: h * 0.035)
                    .offset(y: -h * 0.42)

                // Screen glare
                RoundedRectangle(cornerRadius: w * 0.19, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.22), Color.white.opacity(0)],
                            startPoint: .topLeading,
                            endPoint: .center
                        )
                    )
                    .padding(3)
                    .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
        }
    }
}

/// Marketing names for the identifiers Digger is likely to run on.
func marketingName() -> String {
    let identifier = machineName()
    if let name = deviceMarketingNames[identifier] {
        return name
    }
    if identifier.hasPrefix("iPhone") {
        return "iPhone"
    }
    if identifier.hasPrefix("iPad") {
        return "iPad"
    }
    if identifier.hasPrefix("iPod") {
        return "iPod touch"
    }
    return identifier
}

private let deviceMarketingNames: [String: String] = [
    // iPhone 11
    "iPhone12,1": "iPhone 11",
    "iPhone12,3": "iPhone 11 Pro",
    "iPhone12,5": "iPhone 11 Pro Max",
    // iPhone SE (2nd generation)
    "iPhone12,8": "iPhone SE (2nd generation)",
    // iPhone 12
    "iPhone13,1": "iPhone 12 mini",
    "iPhone13,2": "iPhone 12",
    "iPhone13,3": "iPhone 12 Pro",
    "iPhone13,4": "iPhone 12 Pro Max",
    // iPhone 13
    "iPhone14,4": "iPhone 13 mini",
    "iPhone14,5": "iPhone 13",
    "iPhone14,2": "iPhone 13 Pro",
    "iPhone14,3": "iPhone 13 Pro Max",
    // iPhone SE (3rd generation)
    "iPhone14,6": "iPhone SE (3rd generation)",
    // iPhone 14
    "iPhone14,7": "iPhone 14",
    "iPhone14,8": "iPhone 14 Plus",
    "iPhone15,2": "iPhone 14 Pro",
    "iPhone15,3": "iPhone 14 Pro Max",
    // iPhone 15
    "iPhone15,4": "iPhone 15",
    "iPhone15,5": "iPhone 15 Plus",
    "iPhone16,1": "iPhone 15 Pro",
    "iPhone16,2": "iPhone 15 Pro Max",
    // iPhone 16
    "iPhone17,3": "iPhone 16",
    "iPhone17,4": "iPhone 16 Plus",
    "iPhone17,1": "iPhone 16 Pro",
    "iPhone17,2": "iPhone 16 Pro Max",
    "iPhone17,5": "iPhone 16e",
    // iPhone 17
    "iPhone18,3": "iPhone 17",
    "iPhone18,4": "iPhone Air",
    "iPhone18,1": "iPhone 17 Pro",
    "iPhone18,2": "iPhone 17 Pro Max",
    // iPhone 18 (future)
    "iPhone19,2": "iPhone 18 Pro",
    "iPhone19,3": "iPhone 18 Pro Max",
    // iPads
    "iPad13,18": "iPad (10th generation)",
    "iPad13,19": "iPad (10th generation)",
    "iPad14,8": "iPad Air (11-inch, M2)",
    "iPad14,9": "iPad Air (11-inch, M2)",
    "iPad14,10": "iPad Air (13-inch, M2)",
    "iPad14,11": "iPad Air (13-inch, M2)",
    "iPad16,3": "iPad Pro (11-inch, M4)",
    "iPad16,4": "iPad Pro (11-inch, M4)",
    "iPad16,5": "iPad Pro (13-inch, M4)",
    "iPad16,6": "iPad Pro (13-inch, M4)",
]
