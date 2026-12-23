//
//  HardwareView.swift
//  Digger
//
//  Live hardware dashboard: battery, thermal state, memory, storage, network
//  addresses and local tunnel detection (useful for the Airlift guide).
//

import SwiftUI
import Combine
import Darwin

struct NetworkAddress: Identifiable {
    var id: String { "\(interface)/\(address)" }
    let interface: String
    let address: String
    let family: String
}

struct HardwareView: View {
    @State private var batteryLevel: Float = -1
    @State private var batteryState: UIDevice.BatteryState = .unknown
    @State private var memoryUsed: UInt64 = 0
    @State private var memoryTotal: UInt64 = 0
    @State private var diskTotal: Int64 = 0
    @State private var diskFree: Int64 = 0
    @State private var network: [NetworkAddress] = []
    @State private var tick = false

    private var thermal: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return DGL("Nominal", "Норма")
        case .fair: return DGL("Fair", "Тепло")
        case .serious: return DGL("Serious", "Горячо")
        case .critical: return DGL("Critical", "Критично")
        @unknown default: return "Unknown"
        }
    }

    private var thermalColor: Color {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return .green
        case .fair: return .yellow
        case .serious: return .orange
        case .critical: return .red
        @unknown default: return .gray
        }
    }

    private var batteryText: String {
        guard batteryLevel >= 0 else { return DGL("unavailable", "недоступно") }
        return "\(Int(batteryLevel * 100))%"
    }

    private var batterySymbol: String {
        switch batteryState {
        case .charging: return "battery.100.bolt"
        case .full: return "battery.100"
        case .unplugged: return "battery.75"
        default: return "battery.50"
        }
    }

    private var tunnelAddresses: [NetworkAddress] {
        network.filter { $0.interface.hasPrefix("utun") }
    }

    var body: some View {
        List {
            Section {
                CompatLabeledContent {
                    Text(batteryText).font(.title3.weight(.semibold))
                } label: {
                    Label(DGL("Battery", "Батарея"), systemImage: batterySymbol)
                }
                CompatLabeledContent(DGL("State", "Состояние"), value: batteryStateLabel)
                CompatLabeledContent(DGL("Low Power Mode", "Режим энергосбережения"),
                               value: ProcessInfo.processInfo.isLowPowerModeEnabled ? DGL("on", "вкл") : DGL("off", "выкл"))
            } header: {
                HeaderLabel(DGL("Power", "Питание"), symbol: "bolt.fill")
            }

            Section {
                HStack {
                    Label(DGL("Thermal", "Термальный статус"), systemImage: "thermometer.medium")
                    Spacer()
                    Text(thermal).foregroundStyle(thermalColor)
                }
                HStack {
                    Label(DGL("Memory", "Память"), systemImage: "memorychip")
                    Spacer()
                    Text("\(DiagnosticsReport.bytes(memoryUsed)) / \(DiagnosticsReport.bytes(memoryTotal))")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                HStack {
                    Label(DGL("Storage", "Накопитель"), systemImage: "internaldrive")
                    Spacer()
                    Text("\(DiagnosticsReport.bytes(UInt64(max(0, diskTotal - diskFree)))) / \(DiagnosticsReport.bytes(UInt64(max(0, diskTotal))))")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                CompatLabeledContent(DGL("Uptime", "Время работы"), value: DiagnosticsReport.duration(ProcessInfo.processInfo.systemUptime))
                CompatLabeledContent(DGL("Cores", "Ядра"), value: "\(ProcessInfo.processInfo.processorCount)")
            } header: {
                HeaderLabel(DGL("System", "Система"), symbol: "cpu")
            }

            Section {
                if network.isEmpty {
                    Text(DGL("No interfaces reported.", "Интерфейсы не найдены.")).foregroundStyle(.secondary)
                }
                ForEach(network) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(entry.interface).font(.subheadline.monospaced())
                            Spacer()
                            Text(entry.family).font(.caption2).foregroundStyle(.secondary)
                        }
                        Text(entry.address).font(.caption.monospaced()).textSelection(.enabled)
                    }
                }
            } header: {
                HeaderLabel(DGL("Network", "Сеть"), symbol: "network")
            } footer: {
                Text(tunnelAddresses.isEmpty
                     ? DGL("No utun interface detected. The Airlift on-device transport needs a loopback tunnel.",
                         "Интерфейс utun не найден. Для on-device транспорта Airlift нужен loopback-туннель.")
                     : DGL("utun detected. If it carries 10.7.0.1, the Airlift transport may be usable.",
                         "utun найден. Если на нём есть 10.7.0.1, транспорт Airlift может работать."))
            }

            Section {
                NavigationLink { AirliftGuideView() } label: {
                    Label(DGL("Airlift / Tunnel Guide", "Гайд по Airlift / туннелю"), systemImage: "airplane.departure")
                }
                NavigationLink { DiagnosticsHubView() } label: {
                    Label(DGL("Full Diagnostics", "Полная диагностика"), systemImage: "stethoscope")
                }
            } header: {
                HeaderLabel(DGL("Tools", "Инструменты"), symbol: "wrench.and.screwdriver")
            }
        }
        .navigationTitle(DGL("Hardware", "Железо"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            UIDevice.current.isBatteryMonitoringEnabled = true
            refresh()
        }
        .onReceive(Timer.publish(every: 3, on: .main, in: .common).autoconnect()) { _ in
            refresh()
        }
    }

    private var batteryStateLabel: String {
        switch batteryState {
        case .charging: return DGL("Charging", "Заряжается")
        case .full: return DGL("Full", "Полный")
        case .unplugged: return DGL("Unplugged", "От батареи")
        default: return DGL("Unknown", "Неизвестно")
        }
    }

    private func refresh() {
        batteryLevel = UIDevice.current.batteryLevel
        batteryState = UIDevice.current.batteryState

        memoryTotal = ProcessInfo.processInfo.physicalMemory
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        if result == KERN_SUCCESS {
            let page = UInt64(getpagesize())
            let used = (UInt64(stats.active_count) + UInt64(stats.inactive_count) + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * page
            memoryUsed = min(used, memoryTotal)
        }

        if let values = try? URL(fileURLWithPath: "/var/mobile").resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]) {
            diskTotal = Int64(values.volumeTotalCapacity ?? 0)
            diskFree = values.volumeAvailableCapacityForImportantUsage ?? 0
        }

        network = currentAddresses()
    }

    private func currentAddresses() -> [NetworkAddress] {
        var result: [NetworkAddress] = []
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return [] }
        defer { freeifaddrs(pointer) }

        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            let flags = Int32(entry.pointee.ifa_flags)
            if (flags & IFF_UP) != 0, let addr = entry.pointee.ifa_addr {
                let family = addr.pointee.sa_family
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let name = String(cString: entry.pointee.ifa_name)
                    let address = String(cString: host)
                    if family == UInt8(AF_INET) || family == UInt8(AF_INET6) {
                        if !address.hasPrefix("fe80") {
                            result.append(NetworkAddress(interface: name, address: address, family: family == UInt8(AF_INET) ? "IPv4" : "IPv6"))
                        }
                    }
                }
            }
            cursor = entry.pointee.ifa_next
        }
        return result.sorted { $0.interface < $1.interface }
    }
}
