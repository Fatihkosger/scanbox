import SwiftUI

/// The scan input area: target field, mode switch, scan button and progress.
struct TargetBar: View {
    @Environment(AppModel.self) private var model
    @FocusState private var targetFocused: Bool

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                targetField
                Picker("", selection: $model.scanStyle) {
                    ForEach(ScanStyle.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .disabled(model.isScanning)
                scanButton
            }

            HStack(spacing: 10) {
                validationLabel
                Spacer(minLength: 0)
            }
            .frame(minHeight: 14)

            if model.scanStyle == .advanced {
                advancedRow
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            if model.isScanning || model.phase == .cancelled {
                progressRow
            }

            if model.localNetworkBlocked {
                localNetworkBanner
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .animation(.snappy(duration: 0.2), value: model.scanStyle)
        .animation(.snappy(duration: 0.2), value: model.isScanning)
    }

    private var targetField: some View {
        @Bindable var model = model
        let invalid: Bool = { if case .failure = model.targetValidation, !model.targetText.isEmpty { return true }; return false }()
        return HStack(spacing: 8) {
            Image(systemName: "network")
                .foregroundStyle(.secondary)
                .font(.system(size: 14, weight: .medium))
            TextField(String(localized: "192.168.1.1-254, 192.168.2.0/24"), text: $model.targetText)
                .textFieldStyle(.plain)
                .font(.system(size: 15, weight: .medium, design: .monospaced))
                .focused($targetFocused)
                .onSubmit { model.startScan() }
                .disabled(model.isScanning)
            if !model.recentTargets.isEmpty || NetworkInfo.suggestedTarget() != nil {
                Menu {
                    let suggestions = NetworkInfo.interfaces().map(\.cidr)
                    if !suggestions.isEmpty {
                        Section(String(localized: "This Mac's networks")) {
                            ForEach(suggestions, id: \.self) { s in Button(s) { model.targetText = s } }
                        }
                    }
                    if !model.recentTargets.isEmpty {
                        Section(String(localized: "Recent")) {
                            ForEach(model.recentTargets, id: \.self) { s in Button(s) { model.targetText = s } }
                        }
                    }
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(String(localized: "Recent ranges"))
                .disabled(model.isScanning)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(invalid ? Color.red.opacity(0.7) : (targetFocused ? Color.accentColor.opacity(0.8) : Color.secondary.opacity(0.25)),
                              lineWidth: targetFocused || invalid ? 1.5 : 1)
        )
    }

    private var scanButton: some View {
        Group {
            if model.isScanning {
                Button(role: .cancel) { model.stopScan() } label: {
                    Label(String(localized: "Stop"), systemImage: "stop.fill").frame(minWidth: 70)
                }
                .keyboardShortcut(".", modifiers: .command)
            } else {
                Button { model.startScan() } label: {
                    Label(String(localized: "Scan"), systemImage: "dot.radiowaves.left.and.right").frame(minWidth: 70)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("r", modifiers: .command)
                .disabled(!model.canStart)
            }
        }
        .controlSize(.large)
    }

    @ViewBuilder
    private var validationLabel: some View {
        switch model.targetValidation {
        case .success(let result):
            let count = result.addresses.count
            let groups = result.groups.count
            Label {
                Text(groups > 1 ? String(localized: "\(count) addresses · \(groups) groups") : String(localized: "\(count) addresses"))
            } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        case .failure(let error):
            if !model.targetText.isEmpty {
                Label(error.localizedDescription, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private var advancedRow: some View {
        @Bindable var model = model
        return HStack(spacing: 10) {
            Picker("", selection: $model.advancedMode) {
                Text(String(localized: "Custom ports")).tag(ScanMode.customPorts)
                Text(String(localized: "All ports (1–65535)")).tag(ScanMode.allPorts)
                Text(String(localized: "ARP scan")).tag(ScanMode.arpOnly)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .disabled(model.isScanning)

            switch model.advancedMode {
            case .customPorts:
                HStack(spacing: 6) {
                    Image(systemName: "number").foregroundStyle(.secondary)
                    TextField(String(localized: "22,80,443,8000-8100"), text: $model.portText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, design: .monospaced))
                        .onSubmit { model.startScan() }
                        .disabled(model.isScanning)
                    switch model.portValidation {
                    case .success(let ports): Text(String(localized: "\(ports.count) ports")).font(.caption).foregroundStyle(.secondary)
                    case .failure(let error): Text(error.localizedDescription).font(.caption).foregroundStyle(.red)
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color(nsColor: .textBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.secondary.opacity(0.25)))
            case .allPorts:
                hint(String(localized: "Full TCP scan of every live host. This can take a few minutes."), "clock")
            case .arpOnly:
                hint(String(localized: "Fast discovery of every device on the local network by MAC address (no port scan)."), "bolt")
            case .normal:
                EmptyView()
            }
            Spacer(minLength: 0)
        }
    }

    private func hint(_ text: String, _ symbol: String) -> some View {
        Label(text, systemImage: symbol).font(.caption).foregroundStyle(.secondary)
    }

    private var progressRow: some View {
        HStack(spacing: 10) {
            ProgressView(value: model.fraction)
                .progressViewStyle(.linear)
                .tint(model.phase == .cancelled ? .orange : .accentColor)
            Text(model.phase.label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(minWidth: 140, alignment: .leading)
            Text(String(localized: "\(model.liveAliveCount) devices"))
                .font(.caption.monospacedDigit().weight(.semibold))
                .contentTransition(.numericText())
        }
    }

    private var localNetworkBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.shield").foregroundStyle(.orange)
            Text(String(localized: "Scanbox can't reach the local network. Allow it in System Settings › Privacy & Security › Local Network."))
                .font(.callout)
            Spacer()
            Button(String(localized: "Open Settings")) { model.openLocalNetworkSettings() }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
    }
}
