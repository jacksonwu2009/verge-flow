// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import NetworkExtension

enum Phase { case off, starting, on, stopping }

@MainActor final class Tunnel {
    private(set) var manager: NETunnelProviderManager?
    var phase: Phase {
        switch manager?.connection.status {
        case .connecting, .reasserting: .starting
        case .connected: .on
        case .disconnecting: .stopping
        default: .off
        }
    }
    func restore() async throws {
        #if !targetEnvironment(simulator)
        let all = try await NETunnelProviderManager.loadAllFromPreferences()
        manager = all.first { manager in
            (manager.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == Disk.appID + ".Tunnel"
        }
        #endif
    }
    func start(autoConnect: Bool) async throws {
        #if targetEnvironment(simulator)
        throw Issue("sim_warning")
        #else
        if manager == nil { try await restore() }
        let provider = manager ?? NETunnelProviderManager()
        let proto = NETunnelProviderProtocol()
        proto.providerBundleIdentifier = Disk.appID + ".Tunnel"
        proto.serverAddress = "Verge Flow"
        proto.disconnectOnSleep = false
        provider.protocolConfiguration = proto
        provider.localizedDescription = "Verge Flow"
        provider.isEnabled = true
        if autoConnect {
            let rule = NEOnDemandRuleConnect()
            rule.interfaceTypeMatch = .any
            provider.onDemandRules = [rule]
        } else { provider.onDemandRules = [] }
        provider.isOnDemandEnabled = autoConnect
        do {
            try await provider.saveToPreferences()
            try await provider.loadFromPreferences()
            manager = provider
            if phase == .off { try provider.connection.startVPNTunnel() }
        } catch {
            throw Issue("ios_start_failed")
        }
        #endif
    }
    func stop() async throws {
        if let manager {
            if manager.isOnDemandEnabled {
                manager.isOnDemandEnabled = false
                try await manager.saveToPreferences()
                try await manager.loadFromPreferences()
            }
            manager.connection.stopVPNTunnel()
        }
    }
    // NetworkExtension returns before the provider has finished shutting down.
    // A new start during .disconnecting can be silently ignored.
    func stopAndWait() async throws {
        try await stop()
        let deadline = ContinuousClock.now + .seconds(15)
        while phase != .off {
            if ContinuousClock.now >= deadline { throw Issue("timed_out") }
            try await Task.sleep(for: .milliseconds(100))
        }
    }
    // A successful start request can still read as disconnected until the
    // first status notification. Wait for acknowledgement, not a full connection.
    // Stop waiting on provider failure or if the system never acknowledges.
    func startAndWaitForStatus(autoConnect: Bool) async throws {
        // An earlier session may have failed while the app was suspended.
        Disk.discard("failure")
        try await start(autoConnect: autoConnect)
        let deadline = ContinuousClock.now + .seconds(3)
        while phase == .off && ContinuousClock.now < deadline {
            if (try? Disk.read("failure")) != nil { return }
            try await Task.sleep(for: .milliseconds(100))
        }
    }
    func waitForConnection(revision: String, cancelled: () -> Bool) async throws -> Reply {
        let deadline = ContinuousClock.now + .seconds(45)
        var sawStart = false
        while ContinuousClock.now < deadline {
            if cancelled() { throw CancellationError() }
            switch phase {
            case .on:
                let result = try await send(CoreRequest("status"))
                guard result.running == true, result.revision == revision else { throw Issue("changed") }
                return result
            case .starting: sawStart = true
            case .off, .stopping:
                if let failure = try? Disk.readJSON("failure") as Notice { throw Issue(failure) }
                if sawStart || phase == .stopping { throw Issue("ios_start_failed") }
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw Issue("timed_out")
    }
    func send(_ q: CoreRequest) async throws -> Reply {
        guard let session = manager?.connection as? NETunnelProviderSession, session.status == .connected else {
            throw Issue("offline")
        }
        let message = try JSONEncoder().encode(q)
        let data: Data = try await withCheckedThrowingContinuation { cont in
            do {
                try session.sendProviderMessage(message) { result in
                    if let result { cont.resume(returning: result) }
                    else { cont.resume(throwing: Issue("extension_error")) }
                }
            } catch { cont.resume(throwing: Issue("extension_error")) }
        }
        let result = try JSONDecoder().decode(Reply.self, from: data)
        if let failure = result.failure { throw Issue(failure) }
        if result.error != nil { throw Issue("extension_error") }
        return result
    }
}
