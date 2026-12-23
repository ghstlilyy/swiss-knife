//
//  Compat.swift
//  Swiss Knife
//
//  Shared compatibility layer for the Digger-derived features. Keeps the
//  original call sites working on iOS 15 while routing respring through the
//  existing Swiss Knife pipeline.
//

import Combine
import Foundation
import SwiftUI
import UIKit

let device = UIDevice.current
let fm = FileManager.default
let build = "Release"

enum Errors {
    static var checkLogs = "Check error logs for more detailed information."
}

enum AppMsg {
    static let opFailed = "Restart the app and try again. If this issue persists, your device may be unsupported, or this specific tweak may not work on your device properly."
    static let applied = "Respring your device for changes to take effect."
    static let unsupported = "We're sorry, but the exploits that Swiss Knife relies on are patched in this version. Please exit the app."
}

let swissDocumentsDirectory: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    ?? URL(fileURLWithPath: NSTemporaryDirectory())

let swissTemporaryDirectory: URL = FileManager.default.temporaryDirectory

/// Digger call sites pass English first and Russian second. Swiss Knife's own
/// localization is applied to its native screens, while these bundled strings
/// pick the matching language directly.
func DGL(_ english: String, _ russian: String) -> String {
    AppLocalization.selectedLanguageCode.hasPrefix("ru") ? russian : english
}

// MARK: - Navigation model

struct FMNavObj: Identifiable, Hashable {
    var id: String { url.path + (isContainer ? "-c" : "") + (shouldGrant ? "-g" : "") }
    let url: URL
    let isContainer: Bool
    let shouldGrant: Bool
}

// MARK: - Manager

final class DiggerManager: ObservableObject {
    static let shared = DiggerManager()

    @Published var logOutput = ""
    @Published var shouldRespring = false {
        didSet {
            guard shouldRespring else { return }
            DispatchQueue.main.async {
                SwissKnifeManager.shared.respring()
            }
        }
    }
    @Published var refreshFiles = false

    @Published var fmNavPath = [FMNavObj]()
    @AppStorage("favList") var favorites: [FavoriteItem] = []

    @Published var storedUIFiles = [FileItem]()
    @Published var storedNavURL: URL = URL(fileURLWithPath: "/")

    @AppStorage("pbContainerHash") var pbContainerHash = ""
    @AppStorage("mpContainerHash") var mpContainerHash = ""
    private var leakedPaths = [String]()
    @Published var isFetching = false

    init() {}

    func isFavorited(_ item: FileItem) -> Bool {
        favorites.contains { $0.path == item.fileURL.path }
    }

    func addFavorite(_ item: FileItem, isContainer: Bool = false, shouldGrant: Bool = true) {
        favorites.append(FavoriteItem(label: item.name, path: item.fileURL.path, isContainer: isContainer, shouldGrant: shouldGrant))
    }

    func removeFavorite(_ item: FileItem) {
        if let index = favorites.firstIndex(where: { $0.path == item.fileURL.path }) {
            favorites.remove(at: index)
        }
    }

    @discardableResult
    func resolveCachedContainers() -> Bool {
        var mpDidUpdate = false
        var pbDidUpdate = false
        if let mpPath = containerRegistry.path(for: "com.apple.mobilephone") {
            mpContainerHash = URL(fileURLWithPath: mpPath).lastPathComponent
            mpDidUpdate = true
        }
        if let pbPath = containerRegistry.path(for: "com.apple.PosterBoard") {
            pbContainerHash = URL(fileURLWithPath: pbPath).lastPathComponent
            pbDidUpdate = true
        }
        return mpDidUpdate && pbDidUpdate
    }

    func prepareContainers() {
        if resolveCachedContainers() { return }

        DispatchQueue.global(qos: .utility).async {
            let ok = self.fetchContainerHashes(withInode: 0, force: true)
            if !ok {
                print("(fs) baseline container scan did not find everything, pruning registry")
            }
            containerRegistry.prune()
        }
    }

    @discardableResult
    func fetchContainerHashes(withInode maxInode: Int, force: Bool = false) -> Bool {
        if !force, resolveCachedContainers() { return true }

        let fixedLimit = maxInode > 0 ? maxInode : nil
        if scanContainers(maxInode: fixedLimit) { return true }
        if fixedLimit != nil {
            print("(fs) fixed inode \(maxInode) missed containers, retrying with baseline")
            return scanContainers(maxInode: nil)
        }
        return false
    }

    private func scanContainers(maxInode: Int?) -> Bool {
        var mpDidUpdate = false
        var pbDidUpdate = false
        leakedPaths = fsHandlers.getDirPaths(FSPaths.appContainers, maxInode: maxInode)

        var batch: [(path: String, bundleID: String, kind: String)] = []
        for path in leakedPaths {
            let bid: String?
            if let cached = containerRegistry.bundleID(forPath: path) {
                bid = cached
            } else {
                bid = getBIDFromXattr(URL(fileURLWithPath: path))
            }
            guard let bid else { continue }
            batch.append((path: path, bundleID: bid, kind: "application"))
        }
        containerRegistry.recordBatch(batch)

        if let mpPath = containerRegistry.path(for: "com.apple.mobilephone", validate: false) {
            mpContainerHash = URL(fileURLWithPath: mpPath).lastPathComponent
            mpDidUpdate = true
        }
        if let pbPath = containerRegistry.path(for: "com.apple.PosterBoard", validate: false) {
            pbContainerHash = URL(fileURLWithPath: pbPath).lastPathComponent
            pbDidUpdate = true
        }

        if mpDidUpdate && pbDidUpdate, let maxInode, maxInode >= 100_000 {
            containerRegistry.maxInode = maxInode
        }

        return mpDidUpdate && pbDidUpdate
    }
}

struct InodeOption: Identifiable, Hashable {
    var id: String { String(value) }
    var label: String
    var value: Int
}

func currentRegionCode() -> String? {
    if #available(iOS 16.0, *) {
        return Locale.current.region?.identifier
    }
    return Locale.current.regionCode
}

struct DiggerStrikethrough: ViewModifier {
    let active: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content.strikethrough(active)
        } else if active {
            content.overlay(Rectangle().fill(Color.secondary).frame(height: 1), alignment: .center)
        } else {
            content
        }
    }
}

struct CompatMultilineTextField: View {
    let title: String
    @Binding var text: String

    init(_ title: String, text: Binding<String>) {
        self.title = title
        self._text = text
    }

    @ViewBuilder
    var body: some View {
        if #available(iOS 16.0, *) {
            TextField(title, text: $text, axis: .vertical)
        } else {
            TextField(title, text: $text)
        }
    }
}

// MARK: - Small extensions

extension FileManager {
    func createDirIfNeeded(at url: URL) throws {
        if !fileExists(atPath: url.path) {
            try? createDirectory(at: url, withIntermediateDirectories: true)
        }
    }
}

extension Array: @retroactive RawRepresentable where Element: Codable {
    public init?(rawValue: String) {
        guard let data = rawValue.data(using: .utf8),
              let result = try? JSONDecoder().decode([Element].self, from: data)
        else { return nil }
        self = result
    }

    public var rawValue: String {
        guard let data = try? JSONEncoder().encode(self),
              let result = String(data: data, encoding: .utf8)
        else { return "[]" }
        return result
    }
}

extension ButtonRole {
    static var adaptiveConfirm: ButtonRole? {
        if #available(iOS 26.0, *) {
            return .confirm
        }
        return nil
    }
}

func isSolariumUI() -> Bool {
    if #available(iOS 26.0, *) {
        return true
    }
    return false
}

func openApp(withBID bid: String) {
    LSApplicationWorkspace().openApplication(withBundleID: bid)
}

// MARK: - Sharing

@MainActor
public func shareText(_ text: String, name: String, mimeFallbackExtension: String? = nil) {
    let filename: String
    if name.contains(".") {
        filename = name
    } else {
        filename = name + "." + (mimeFallbackExtension ?? "txt")
    }
    let url = swissTemporaryDirectory.appendingPathComponent(filename)
    do {
        try text.write(to: url, atomically: true, encoding: .utf8)
        presentShareSheet(with: url)
    } catch {
        Alertinator.shared.alert(title: "Could not create file", body: error.localizedDescription)
    }
}

@MainActor
public func presentShareSheet(with items: [Any]) {
    guard !items.isEmpty else { return }
    if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
       let window = windowScene.windows.first,
       var topController = window.rootViewController {
        while let presentedViewController = topController.presentedViewController {
            topController = presentedViewController
        }
        let activityViewController = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if UIDevice.current.userInterfaceIdiom == .pad {
            activityViewController.popoverPresentationController?.sourceView = topController.view
            activityViewController.popoverPresentationController?.sourceRect = CGRect(
                x: topController.view.bounds.midX,
                y: topController.view.bounds.midY,
                width: 0, height: 0
            )
            activityViewController.popoverPresentationController?.permittedArrowDirections = []
        }
        topController.present(activityViewController, animated: true)
    }
}

// MARK: - SwiftUI compatibility shims

struct CompatNavigationStack<Content: View>: View {
    @ViewBuilder var content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        NavigationView {
            content()
        }
        .navigationViewStyle(.stack)
    }
}

struct CompatLabeledContent<Label: View, Content: View>: View {
    var label: Label
    var content: Content

    init(_ title: String, value: String) where Label == Text, Content == Text {
        self.label = Text(title)
        self.content = Text(value)
    }

    init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
        self.label = label()
        self.content = content()
    }

    var body: some View {
        HStack {
            label
            Spacer(minLength: 12)
            content
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
    }
}

struct CompatContentUnavailableView: View {
    let title: String
    let symbol: String
    let descriptionView: Text?

    init(_ title: String, systemImage: String, description: Text? = nil) {
        self.title = title
        self.symbol = systemImage
        self.descriptionView = description
    }

    init(title: String, symbol: String, descriptionText: String?) {
        self.title = title
        self.symbol = symbol
        self.descriptionView = descriptionText.map { Text($0) }
    }

    static func search(text: String) -> CompatContentUnavailableView {
        CompatContentUnavailableView(
            title: DGL("No Results", "Ничего не найдено"),
            symbol: "magnifyingglass",
            descriptionText: DGL("No results for \"\(text)\"", "Нет результатов по запросу «\(text)»")
        )
    }

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text(title)
                .font(.headline)
            if let descriptionView {
                descriptionView
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding()
    }
}

extension View {
    @ViewBuilder
    func applyDiggerSheetDetents() -> some View {
        if #available(iOS 16.0, *) {
            self.presentationDetents([.medium, .large])
        } else {
            self
        }
    }

    @ViewBuilder
    func applyDiggerSheetFraction() -> some View {
        if #available(iOS 16.0, *) {
            self.presentationDetents([.fraction(0.3)])
        } else {
            self
        }
    }

    @ViewBuilder
    func compatNavigationSubtitle(_ subtitle: String) -> some View {
        if #available(iOS 26.0, *) {
            self.navigationSubtitle(subtitle)
        } else {
            self
        }
    }

    @ViewBuilder
    func scrollDismissesKeyboardCompat() -> some View {
        if #available(iOS 16.0, *) {
            self.scrollDismissesKeyboard(.interactively)
        } else {
            self
        }
    }

    /// Single-argument compatible onChange overload used by Digger screens.
    @ViewBuilder
    func compatibleOnChange<V: Equatable>(of value: V, initial: Bool = false, action: @escaping (_ newValue: V) -> Void) -> some View {
        if #available(iOS 17.0, *) {
            self.onChange(of: value, initial: initial) { _, new in
                action(new)
            }
        } else {
            self.onChange(of: value) { newValue in
                action(newValue)
            }
            .onAppear {
                if initial { action(value) }
            }
        }
    }
}

// MARK: - PartyUI additions used by Digger screens

var chevronSpacing: CGFloat {
    if #available(iOS 26.0, *) { return 1 } else { return 0 }
}

struct Chevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.body.weight(.semibold))
            .foregroundStyle(Color(uiColor: .tertiaryLabel))
            .imageScale(.small)
            .padding(.trailing, chevronSpacing)
    }
}

struct ConfirmButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        if #available(iOS 26.0, *) {
            configuration.label
                .buttonStyle(.plain)
                .foregroundStyle(isEnabled ? Color(.label) : .gray)
                .font(.body.weight(.medium))
                .frame(maxWidth: .infinity)
                .padding()
                .contentShape(.capsule)
                .glassEffect(.regular.interactive().tint(isEnabled ? .blue : Color.clear), in: .capsule)
        } else {
            configuration.label
                .buttonStyle(.plain)
                .foregroundStyle(isEnabled ? Color(.label) : .gray)
                .font(.body.weight(.medium))
                .frame(maxWidth: .infinity)
                .padding()
                .contentShape(.capsule)
                .background(isEnabled ? Color.accentColor : Color(.systemGray), in: .capsule)
        }
    }
}

struct ActionButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        if #available(iOS 26.0, *) {
            configuration.label
                .buttonStyle(.plain)
                .foregroundStyle(isEnabled ? Color(.label) : .gray)
                .font(.body.weight(.medium))
                .padding()
                .contentShape(.capsule)
                .glassEffect(.regular.interactive(), in: .capsule)
        } else {
            configuration.label
                .buttonStyle(.plain)
                .foregroundStyle(isEnabled ? Color(.label) : .gray)
                .font(.body.weight(.medium))
                .padding()
                .contentShape(.capsule)
                .background(isEnabled ? Color.accentColor : Color(.systemGray), in: .capsule)
        }
    }
}

struct RectangleButtonStyle<S: Shape>: PrimitiveButtonStyle {
    var color: Color = .accentColor
    var shape: S
    var useFullWidth: Bool
    @Environment(\.isEnabled) private var isEnabled

    init(color: Color = .accentColor, foregroundStyle: Color = .accentColor, shape: S = RoundedRectangle(cornerRadius: cornerRad.component), useFullWidth: Bool = true) {
        self.color = color
        self.shape = shape
        self.useFullWidth = useFullWidth
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .buttonStyle(.plain)
            .foregroundStyle(isEnabled ? color : .gray)
            .frame(maxWidth: useFullWidth ? .infinity : nil)
            .padding()
            .contentShape(shape)
            .background(isEnabled ? color.opacity(0.2) : Color(.systemGray).opacity(0.2), in: shape)
            .background(.ultraThinMaterial, in: shape)
            .onTapGesture(perform: configuration.trigger)
    }
}
