import Foundation
import SwiftUI

@main
enum Main {
    static func main() {
        let args = CommandLine.arguments
        if let index = args.firstIndex(of: "--scan"), index + 1 < args.count {
            CommandLineScan.run(target: args[index + 1], mode: args.contains("--arp") ? .arpOnly : (args.contains("--all") ? .allPorts : .normal))
            return
        }
        if let index = args.firstIndex(of: "--snapshot"), index + 1 < args.count {
            let target = args.firstIndex(of: "--target").map { args[$0 + 1] } ?? (NetworkInfo.suggestedTarget() ?? "192.168.1.0/24")
            SnapshotRenderer.run(output: args[index + 1], target: target, dark: args.contains("--dark"),
                                 inspector: args.contains("--inspector"), empty: args.contains("--empty"))
            return
        }
        ScanboxApp.main()
    }
}

/// Headless mode used for diagnostics: `Scanbox --scan 192.168.1.0/24 [--arp|--all]`.
enum CommandLineScan {
    static func run(target: String, mode: ScanMode) {
        let parsed: TargetParser.Result
        do { parsed = try TargetParser.parse(target) } catch {
            FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8)); exit(2)
        }
        let semaphore = DispatchSemaphore(value: 0)
        let started = Date()
        Task.detached {
            let engine = ScanEngine(targets: parsed.addresses, options: ScanOptions(mode: mode))
            var last: ScanSnapshot?
            for await snapshot in engine.run() {
                last = snapshot
                FileHandle.standardError.write(Data(String(format: "\r%@ %3.0f%%  alive=%d   ", snapshot.phase.rawValue, snapshot.fraction * 100, snapshot.aliveCount).utf8))
            }
            print("")
            for device in last?.devices ?? [] {
                let ports = device.openPorts.map { "\($0.port)" + ($0.title.map { "(\($0))" } ?? "") }.joined(separator: ",")
                let services = device.bonjourServices.map(\.type).joined(separator: ",")
                print([device.isOnline ? "ON " : "off", device.kind.rawValue.padding(toLength: 8, withPad: " ", startingAt: 0),
                       device.ipString.padding(toLength: 16, withPad: " ", startingAt: 0),
                       (device.mac ?? "-").padding(toLength: 18, withPad: " ", startingAt: 0),
                       "name=\(device.displayName)", "vendor=\(device.vendorDisplay)", "model=\(device.model ?? device.upnpModel ?? "")",
                       "ttl=\(device.ttl.map(String.init) ?? "-")", "src=\(device.sources.joined(separator: "+"))",
                       "ports=\(ports)", "mdns=\(services)"].joined(separator: " "))
            }
            print(String(format: "blocked=%@ duration=%.1fs", last?.localNetworkBlocked == true ? "yes" : "no", Date().timeIntervalSince(started)))
            semaphore.signal()
        }
        semaphore.wait()
    }
}
