import SwiftUI
import AppKit

struct SettingsView: View {
    @AppStorage("appLanguage") private var language = "system"
    @AppStorage("portTimeout") private var portTimeout = 0.9
    @State private var needsRestart = false

    var body: some View {
        Form {
            Section {
                Picker(String(localized: "Language"), selection: $language) {
                    Text(String(localized: "System")).tag("system")
                    Text("English").tag("en")
                    Text("Türkçe").tag("tr")
                }
                .onChange(of: language) { _, value in
                    if value == "system" {
                        UserDefaults.standard.removeObject(forKey: "AppleLanguages")
                    } else {
                        UserDefaults.standard.set([value], forKey: "AppleLanguages")
                    }
                    needsRestart = true
                }
                if needsRestart {
                    HStack {
                        Text(String(localized: "Restart Scanbox to apply the language."))
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button(String(localized: "Restart Now")) { relaunch() }
                    }
                }
            }
            Section {
                LabeledContent(String(localized: "Port timeout")) {
                    HStack {
                        Slider(value: $portTimeout, in: 0.3...3.0, step: 0.1)
                        Text(String(format: "%.1f s", portTimeout)).monospacedDigit().frame(width: 44, alignment: .trailing)
                    }
                }
                Text(String(localized: "Longer timeouts find slow devices but make scans take longer. Remote networks always use at least 1.5 s."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize()
    }

    private func relaunch() {
        let url = Bundle.main.bundleURL
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}
