import SwiftUI
import SwiftData

struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \ScanRecord.date, order: .reverse) private var records: [ScanRecord]
    @State private var renaming: ScanRecord?
    @State private var newName = ""
    @State private var confirmDelete: ScanRecord?

    var body: some View {
        @Bindable var model = model
        List(selection: $model.sidebarSelection) {
            Section(String(localized: "Scan")) {
                Label {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.isScanning ? String(localized: "Scanning…") : String(localized: "New Scan"))
                        if model.isScanning, let title = model.liveTitle {
                            Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                } icon: {
                    Image(systemName: model.isScanning ? "dot.radiowaves.left.and.right" : "plus.magnifyingglass")
                        .symbolEffect(.variableColor.iterative, isActive: model.isScanning)
                }
                .tag(SidebarItem.live)
            }

            Section(String(localized: "Saved Scans")) {
                if records.isEmpty {
                    Text(String(localized: "Finished scans appear here."))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                ForEach(records) { record in
                    RecordRow(record: record)
                        .tag(SidebarItem.record(record.id))
                        .contextMenu {
                            Button(String(localized: "Rename…")) { newName = record.name; renaming = record }
                            Button(String(localized: "Export to Excel…")) {
                                model.exportExcel(devices: model.devices(for: record.id), title: record.name, date: record.date)
                            }
                            Button(String(localized: "Scan Again")) {
                                model.targetText = record.targets
                                model.startScan()
                            }
                            .disabled(model.isScanning)
                            Divider()
                            Button(String(localized: "Delete"), role: .destructive) { confirmDelete = record }
                        }
                }
            }
        }
        .listStyle(.sidebar)
        .onChange(of: model.sidebarSelection) { _, selection in
            if case .record(let id) = selection, let record = records.first(where: { $0.id == id }) {
                model.selectedDeviceIDs = []
                model.selectRecord(record)
            }
        }
        .alert(String(localized: "Rename Scan"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField(String(localized: "Name"), text: $newName)
            Button(String(localized: "Save")) {
                let trimmed = newName.trimmingCharacters(in: .whitespaces)
                if let renaming, !trimmed.isEmpty { renaming.name = trimmed; try? model.modelContext?.save() }
                renaming = nil
            }
            Button(String(localized: "Cancel"), role: .cancel) { renaming = nil }
        }
        .confirmationDialog(String(localized: "Delete this scan?"), isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button(String(localized: "Delete"), role: .destructive) {
                if let confirmDelete { model.deleteRecord(confirmDelete) }
                confirmDelete = nil
            }
        } message: {
            Text(String(localized: "The saved results will be removed. Notes stay attached to the devices."))
        }
    }
}

private struct RecordRow: View {
    let record: ScanRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(record.name).lineLimit(1)
            HStack(spacing: 4) {
                Text(record.date.formatted(.dateTime.day().month(.abbreviated).hour().minute()))
                Text("·")
                Text(String(localized: "\(record.onlineCount)/\(record.deviceCount) online"))
                if record.mode != .normal {
                    Text("·")
                    Text(record.mode.shortLabel)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .padding(.vertical, 1)
    }
}

extension ScanMode {
    var shortLabel: String {
        switch self {
        case .normal: String(localized: "Normal")
        case .customPorts: String(localized: "Custom ports")
        case .allPorts: String(localized: "All ports")
        case .arpOnly: "ARP"
        }
    }
}
