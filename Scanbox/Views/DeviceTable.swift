import SwiftUI

extension DiscoveredDevice {
    var macSortKey: String { mac ?? "~" }
    var kindSortKey: String { "\(isOnline ? 0 : 1)\(kind.rawValue)" }
    var nameSortKey: String { displayName.isEmpty ? "~" : displayName.lowercased() }
    var vendorSortKey: String { vendorDisplay.isEmpty ? "~" : vendorDisplay.lowercased() }
}

struct DeviceTable: View {
    @Environment(AppModel.self) private var model
    let devices: [DiscoveredDevice]

    var body: some View {
        @Bindable var model = model
        Table(devices, selection: $model.selectedDeviceIDs, sortOrder: $model.sortOrder) {
            TableColumn(String(localized: "Status"), value: \.kindSortKey) { device in
                DeviceIcon(kind: device.kind, online: device.isOnline, size: 30)
                    .frame(maxWidth: .infinity)
                    .help("\(device.kind.label) — \(device.isOnline ? String(localized: "Online") : String(localized: "Offline"))")
            }
            .width(min: 44, ideal: 52, max: 64)

            TableColumn(String(localized: "Name"), value: \.nameSortKey) { device in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(device.displayName.isEmpty ? "—" : device.displayName)
                            .fontWeight(.medium)
                            .foregroundStyle(device.displayName.isEmpty ? .tertiary : .primary)
                            .lineLimit(1)
                        if device.isSelf { badge(String(localized: "This Mac"), .blue) }
                        if device.isGateway { badge(String(localized: "Gateway"), .orange) }
                    }
                    Text(device.kind.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .opacity(device.isOnline ? 1 : 0.6)
            }
            .width(min: 140, ideal: 200)

            TableColumn(String(localized: "IP"), value: \.ip) { device in
                VStack(alignment: .leading, spacing: 4) {
                    Text(device.ipString)
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)
                    ServiceChipsRow(device: device)
                }
                .padding(.vertical, 3)
                .opacity(device.isOnline ? 1 : 0.6)
            }
            .width(min: 170, ideal: 260)

            TableColumn(String(localized: "Manufacturer"), value: \.vendorSortKey) { device in
                Text(device.vendorDisplay.isEmpty ? "—" : device.vendorDisplay)
                    .foregroundStyle(device.vendorDisplay.isEmpty ? .tertiary : (device.macIsRandomized && device.vendor == nil ? .secondary : .primary))
                    .lineLimit(2)
                    .opacity(device.isOnline ? 1 : 0.6)
            }
            .width(min: 100, ideal: 170)

            TableColumn(String(localized: "MAC Address"), value: \.macSortKey) { device in
                Text(device.mac?.uppercased() ?? "—")
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(device.mac == nil ? .tertiary : .primary)
                    .textSelection(.enabled)
                    .opacity(device.isOnline ? 1 : 0.6)
            }
            .width(min: 130, ideal: 150)

            TableColumn(String(localized: "Note")) { device in
                NoteField(device: device)
            }
            .width(min: 120, ideal: 220)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: true))
        .contextMenu(forSelectionType: UInt32.self) { ids in
            contextMenu(for: ids)
        } primaryAction: { ids in
            if ids.count == 1 { model.showInspector = true }
        }
    }

    private func badge(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.system(size: 9.5, weight: .semibold))
            .padding(.horizontal, 5).padding(.vertical, 1)
            .foregroundStyle(color)
            .background(Capsule().fill(color.opacity(0.14)))
    }

    @ViewBuilder
    private func contextMenu(for ids: Set<UInt32>) -> some View {
        let selected = devices.filter { ids.contains($0.id) }
        if let device = selected.first, selected.count == 1 {
            Button(String(localized: "Copy IP Address")) { model.copy(device.ipString) }
            if let mac = device.mac { Button(String(localized: "Copy MAC Address")) { model.copy(mac.uppercased()) } }
            if !device.displayName.isEmpty { Button(String(localized: "Copy Name")) { model.copy(device.displayName) } }
            if !device.openPorts.filter({ $0.scheme != nil }).isEmpty {
                Divider()
                ForEach(device.openPorts.filter { $0.scheme != nil }) { service in
                    Button(String(localized: "Open \(service.name) (\(String(service.port)))")) { model.open(service, on: device) }
                }
            }
            Divider()
            Button(String(localized: "Scan This Device")) {
                model.targetText = device.ipString
                model.startScan()
            }
            .disabled(model.isScanning)
            Button(String(localized: "Show Details")) { model.showInspector = true }
        } else if !selected.isEmpty {
            Button(String(localized: "Copy IP Addresses")) { model.copy(selected.map(\.ipString).joined(separator: "\n")) }
        }
    }
}

/// Inline editable note. Saves on Return, focus loss, or after a short pause while typing.
struct NoteField: View {
    @Environment(AppModel.self) private var model
    let device: DiscoveredDevice
    @State private var text = ""
    @State private var saveTask: Task<Void, Never>?
    @FocusState private var focused: Bool

    var body: some View {
        TextField(String(localized: "Add note…"), text: $text)
            .textFieldStyle(.plain)
            .focused($focused)
            .onAppear { text = model.note(for: device) }
            .onChange(of: device.noteKey) { text = model.note(for: device) }
            .onChange(of: model.note(for: device)) { _, newValue in if !focused { text = newValue } }
            .onChange(of: text) { _, newValue in
                saveTask?.cancel()
                saveTask = Task {
                    await Task.sleep(seconds: 0.6)
                    guard !Task.isCancelled else { return }
                    model.setNote(newValue, for: device)
                }
            }
            .onSubmit { model.setNote(text, for: device) }
            .onChange(of: focused) { _, isFocused in if !isFocused { model.setNote(text, for: device) } }
    }
}
