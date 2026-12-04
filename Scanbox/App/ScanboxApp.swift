import SwiftUI
import SwiftData

struct ScanboxApp: App {
    @State private var model = AppModel()

    init() {
        NetworkInfo.raiseFileLimit()
        DispatchQueue.global(qos: .utility).async { OUIDatabase.shared.preload() }
        LocalNetworkPermission.requestEarly()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(model)
                .frame(minWidth: 980, minHeight: 560)
        }
        .defaultSize(width: 1280, height: 780)
        .modelContainer(for: [ScanRecord.self, DeviceNote.self])
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu(String(localized: "Scan")) {
                Button(String(localized: "Start Scan")) { model.startScan() }
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(!model.canStart)
                Button(String(localized: "Stop Scan")) { model.stopScan() }
                    .keyboardShortcut(".", modifiers: .command)
                    .disabled(!model.isScanning)
                Divider()
                Button(String(localized: "Export to Excel…")) { model.exportCurrent() }
                    .keyboardShortcut("e", modifiers: .command)
                    .disabled(model.currentDevices.isEmpty)
            }
        }

        Settings {
            SettingsView()
        }
    }
}
