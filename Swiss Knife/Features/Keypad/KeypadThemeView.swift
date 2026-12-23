//
//  KeypadThemeView.swift
//  Digger
//
//  X3: generate a complete dialer theme (solid or gradient keys) on-device and
//  push it into the existing TelephonyUI cache pipeline.
//

import SwiftUI

struct KeypadThemePreset: Identifiable {
    var id: String { name }
    let name: String
    let top: Color
    let bottom: Color
    let label: Color

    static let all: [KeypadThemePreset] = [
        .init(name: "Midnight", top: Color(white: 0.16), bottom: Color(white: 0.08), label: .white),
        .init(name: "Frost", top: .white, bottom: Color(white: 0.86), label: .black),
        .init(name: "Neon", top: Color(red: 0.12, green: 0.9, blue: 0.7), bottom: Color(red: 0.03, green: 0.35, blue: 0.45), label: .white),
        .init(name: "Sunset", top: Color(red: 1.0, green: 0.55, blue: 0.35), bottom: Color(red: 0.65, green: 0.16, blue: 0.35), label: .white),
        .init(name: "Ocean", top: Color(red: 0.25, green: 0.55, blue: 1.0), bottom: Color(red: 0.08, green: 0.2, blue: 0.55), label: .white),
        .init(name: "Mono", top: Color(white: 0.95), bottom: Color(white: 0.75), label: Color(white: 0.15))
    ]
}

struct KeypadThemeView: View {
    @StateObject private var kpMgr = KeypadManager.shared
    @Environment(\.dismiss) private var dismiss

    @State private var top: Color = Color(white: 0.16)
    @State private var bottom: Color = Color(white: 0.08)
    @State private var labelColor: Color = .white
    @State private var useGradient = true
    @State private var cornerRadius: Double = 42
    @State private var fontSize: Double = 34
    @State private var previews: [KeypadID: UIImage] = [:]
    @State private var selectedPreset = "Midnight"

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 3)

    var body: some View {
        List {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(KeypadThemePreset.all) { preset in
                            Button {
                                selectedPreset = preset.name
                                top = preset.top
                                bottom = preset.bottom
                                labelColor = preset.label
                                rebuildPreviews()
                            } label: {
                                VStack(spacing: 6) {
                                    RoundedRectangle(cornerRadius: 12)
                                        .fill(LinearGradient(colors: [preset.top, preset.bottom], startPoint: .top, endPoint: .bottom))
                                        .frame(width: 54, height: 54)
                                        .overlay {
                                            Image(systemName: selectedPreset == preset.name ? "checkmark.circle.fill" : "circle")
                                                .foregroundStyle(preset.label.opacity(0.9))
                                        }
                                    Text(preset.name).font(.caption2)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                HeaderLabel(DGL("Presets", "Пресеты"), symbol: "paintpalette")
            }

            Section {
                ColorPicker(DGL("Top / Background", "Верх / фон"), selection: $top, supportsOpacity: false)
                ColorPicker(DGL("Bottom", "Низ"), selection: $bottom, supportsOpacity: false)
                ColorPicker(DGL("Labels", "Подписи"), selection: $labelColor, supportsOpacity: false)
                Toggle(DGL("Gradient", "Градиент"), isOn: $useGradient)
                HStack {
                    Text(DGL("Corner radius", "Радиус углов"))
                    Slider(value: $cornerRadius, in: 0...90, step: 1)
                    Text("\(Int(cornerRadius))").font(.caption.monospacedDigit()).frame(width: 28)
                }
                HStack {
                    Text(DGL("Font size", "Размер шрифта"))
                    Slider(value: $fontSize, in: 16...60, step: 1)
                    Text("\(Int(fontSize))").font(.caption.monospacedDigit()).frame(width: 28)
                }
            } header: {
                HeaderLabel(DGL("Colors", "Цвета"), symbol: "eyedropper")
            }

            Section {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(KeypadID.allCases, id: \.self) { id in
                        if let image = previews[id] {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: 88)
                        } else {
                            RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)).frame(height: 74)
                        }
                    }
                }
                .padding(.vertical, 6)
            } header: {
                HeaderLabel(DGL("Preview", "Предпросмотр"), symbol: "eye")
            } footer: {
                Text(DGL("Preview uses the same renderer that is written to TelephonyUI. Sizes follow the keys currently loaded in the editor.",
                       "Предпросмотр использует тот же рендерер, что пишет в TelephonyUI. Размеры берутся из текущих клавиш редактора."))
            }

            Section {
                Button {
                    applyTheme()
                } label: {
                    Label(DGL("Apply Theme to Keys", "Применить тему к клавишам"), systemImage: "checkmark.circle")
                }
            } footer: {
                Text(DGL("After applying, open the Phone app and change the keypad appearance so the new images are picked up.",
                       "После применения откройте Phone и смените внешний вид клавиатуры, чтобы подхватились новые изображения."))
            }
        }
        .navigationTitle(DGL("Theme Generator", "Генератор темы"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: rebuildPreviews)
        .compatibleOnChange(of: top) { _ in rebuildPreviews() }
        .compatibleOnChange(of: bottom) { _ in rebuildPreviews() }
        .compatibleOnChange(of: labelColor) { _ in rebuildPreviews() }
        .compatibleOnChange(of: useGradient) { _ in rebuildPreviews() }
        .compatibleOnChange(of: cornerRadius) { _ in rebuildPreviews() }
        .compatibleOnChange(of: fontSize) { _ in rebuildPreviews() }
    }

    private func keySize(for id: KeypadID) -> CGSize {
        if let item = kpMgr.mpKeypad.first(where: { $0.kpID == id }),
           let image = UIImage(data: item.imgData), image.size.width > 10 {
            return image.size
        }
        return CGSize(width: 205, height: 205)
    }

    private func rebuildPreviews() {
        var result: [KeypadID: UIImage] = [:]
        for id in KeypadID.allCases {
            result[id] = render(id: id, size: keySize(for: id), maxPreview: 200)
        }
        previews = result
    }

    private func label(for id: KeypadID) -> (String, String) {
        switch id {
        case .one: return ("1", "")
        case .two: return ("2", "ABC")
        case .three: return ("3", "DEF")
        case .four: return ("4", "GHI")
        case .five: return ("5", "JKL")
        case .six: return ("6", "MNO")
        case .seven: return ("7", "PQRS")
        case .eight: return ("8", "TUV")
        case .nine: return ("9", "WXYZ")
        case .star: return ("✻", "")
        case .zero: return ("0", "+")
        case .pound: return ("#", "")
        }
    }

    private func render(id: KeypadID, size: CGSize, maxPreview: CGFloat? = nil) -> UIImage {
        let target: CGSize
        if let maxPreview {
            let scale = maxPreview / max(size.width, size.height)
            target = CGSize(width: max(size.width * scale, 1), height: max(size.height * scale, 1))
        } else {
            target = size
        }

        let renderer = UIGraphicsImageRenderer(size: target)
        return renderer.image { context in
            let rect = CGRect(origin: .zero, size: target)
            let path = UIBezierPath(roundedRect: rect, cornerRadius: min(cornerRadius * (target.width / max(size.width, 1)), target.width / 2))
            path.addClip()

            if useGradient {
                let colors = [UIColor(top).cgColor, UIColor(bottom).cgColor] as CFArray
                if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                    context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: target.height), options: [])
                }
            } else {
                UIColor(top).setFill()
                path.fill()
            }

            let (main, sub) = label(for: id)
            let mainFont = UIFont.systemFont(ofSize: fontSize * (target.width / max(size.width, 1)), weight: .regular)
            let subFont = UIFont.systemFont(ofSize: fontSize * 0.36 * (target.width / max(size.width, 1)), weight: .semibold)
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center

            let mainAttributes: [NSAttributedString.Key: Any] = [
                .font: mainFont, .foregroundColor: UIColor(labelColor), .paragraphStyle: paragraph
            ]
            let mainString = NSAttributedString(string: main, attributes: mainAttributes)
            let mainSize = mainString.size()
            let totalHeight = mainSize.height + (sub.isEmpty ? 0 : subFont.lineHeight * 0.8)
            let mainY = (target.height - totalHeight) / 2
            mainString.draw(in: CGRect(x: 0, y: mainY, width: target.width, height: mainSize.height))

            if !sub.isEmpty {
                let subAttributes: [NSAttributedString.Key: Any] = [
                    .font: subFont, .foregroundColor: UIColor(labelColor).withAlphaComponent(0.7), .paragraphStyle: paragraph,
                    .kern: subFont.pointSize * 0.18
                ]
                NSAttributedString(string: sub, attributes: subAttributes)
                    .draw(in: CGRect(x: 0, y: mainY + mainSize.height, width: target.width, height: subFont.lineHeight))
            }
        }
    }

    private func applyTheme() {
        var updated = 0
        for id in KeypadID.allCases {
            let image = render(id: id, size: keySize(for: id))
            if let data = image.pngData() {
                kpMgr.updateKeypadItem(forID: id, withData: data)
                updated += 1
            }
        }
        Haptic.shared.play(.soft)
        Alertinator.shared.alert(
            title: updated > 0 ? DGL("Theme ready", "Тема готова") : DGL("Could not render theme", "Не удалось собрать тему"),
            body: updated > 0
                ? DGL("Tap Apply in the Dialer Themer, then open the Phone app and change the keypad appearance.",
                    "Нажмите Apply в редакторе дозвона, затем откройте Phone и смените внешний вид клавиатуры.")
                : AppMsg.opFailed
        )
    }
}
