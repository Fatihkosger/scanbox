import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 320)
        } detail: {
            VStack(spacing: 0) {
                TargetBar()
                Divider()
                results
            }
            .inspector(isPresented: $model.showInspector) {
                DeviceInspector(model: model, device: model.selectedDevice)
                    .inspectorColumnWidth(min: 260, ideal: 300, max: 420)
            }
        }
        .navigationTitle("Scanbox")
        .navigationSubtitle(subtitle)
        .searchable(text: $model.searchText, placement: .toolbar, prompt: Text(String(localized: "Filter devices")))
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Picker(String(localized: "Status"), selection: $model.statusFilter) {
                    ForEach(StatusFilter.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .help(String(localized: "Show online / offline devices"))

                Button { model.exportCurrent() } label: {
                    Label(String(localized: "Export to Excel"), systemImage: "tablecells")
                }
                .help(String(localized: "Export to Excel (.xlsx)"))
                .disabled(model.currentDevices.isEmpty)

                Button { model.showInspector.toggle() } label: {
                    Label(String(localized: "Details"), systemImage: "sidebar.right")
                }
                .help(String(localized: "Show or hide device details"))
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                Text(toast)
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .shadow(radius: 6, y: 2)
                    .padding(.bottom, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: model.toast)
        .onAppear {
            model.attach(modelContext)
            if UserDefaults.standard.bool(forKey: "autoScan") { model.startScan() }
        }
    }

    private var subtitle: String {
        let devices = model.currentDevices
        guard !devices.isEmpty else { return "" }
        let online = devices.filter(\.isOnline).count
        return String(localized: "\(online) online · \(devices.count) devices")
    }

    @ViewBuilder
    private var results: some View {
        let devices = model.filteredDevices
        if model.currentDevices.isEmpty {
            if model.isScanning {
                VStack(spacing: 14) {
                    ProgressView().controlSize(.large)
                    Text(model.phase.label).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                EmptyStateView()
            }
        } else if devices.isEmpty {
            ContentUnavailableView.search(text: model.searchText)
        } else {
            DeviceTable(model: model, devices: devices)
        }
    }
}

private struct EmptyStateView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 14) {
                ForEach([DeviceKind.laptop, .phone, .tv, .printer, .router, .iot], id: \.self) { kind in
                    DeviceIcon(kind: kind, online: true, size: 38)
                }
            }
            VStack(spacing: 6) {
                Text(String(localized: "Scan your network"))
                    .font(.title2.weight(.semibold))
                Text(String(localized: "Enter a range like 192.168.1.1-254 or 192.168.1.0/24. Separate several ranges with commas."))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 420)
            }
            if let suggestion = NetworkInfo.suggestedTarget() {
                Button {
                    model.targetText = suggestion
                    model.startScan()
                } label: {
                    Label(String(localized: "Scan \(suggestion)"), systemImage: "dot.radiowaves.left.and.right")
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
