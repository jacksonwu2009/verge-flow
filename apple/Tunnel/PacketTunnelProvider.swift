// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import NetworkExtension
import Network
import Darwin

/// Use the public packetFlow API. No reflection or file-descriptor discovery.
final class PacketTunnelProvider: NEPacketTunnelProvider {
    private let control = DispatchQueue(label: "app.vergeflow.tunnel.control", qos: .userInitiated)
    private let sender = DispatchQueue(label: "app.vergeflow.tunnel.egress", qos: .userInitiated)
    private var monitor: NWPathMonitor?
    private let gate = NSLock()
    private var running = false
    private var generation = 0
    private var revision: String?
    private func sessionRevision(_ next: String? = nil) -> String? {
        gate.lock(); defer { gate.unlock() }
        if let next { revision = next }
        return revision
    }
    private var startReply: ((Error?) -> Void)?
    private func valid(_ key: Int) -> Bool {
        gate.lock(); defer { gate.unlock() }
        return running && generation == key
    }
    @discardableResult private func reset(_ up: Bool) -> Int {
        gate.lock(); defer { gate.unlock() }
        running = up; generation &+= 1; revision = nil
        return generation
    }
    private func started(_ error: Error?) {
        let reply = startReply; startReply = nil
        if let error {
            reset(false)
            _ = try? Engine.call(CoreRequest("stop"))
            Disk.writeFailure(safeNotice(error))
        }
        reply?(error)
    }
    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        control.async {
            Translations.refresh()
            self.startReply = completionHandler
            let token = self.reset(true)
            Disk.discard("failure")
            do {
                let launch: LaunchConfig = try Disk.readJSON("launch.json")
                _ = self.sessionRevision(launch.revision)
                var q = launch.request
                q.op = "activate"
                let directory = try Disk.path("tunnel-core")
                q.home = directory.path
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                // Copy over prevalidated Geo resources only. Do not share mutable cache databases with the app.
                for name in ["geoip.metadb", "GeoIP.dat", "GeoSite.dat", "ASN.mmdb"] {
                    let src = try Disk.path("app-core").appendingPathComponent(name)
                    let dst = directory.appendingPathComponent(name)
                    if let length = try? src.resourceValues(forKeys:[.fileSizeKey]).fileSize,
                       (try? dst.resourceValues(forKeys:[.fileSizeKey]).fileSize) != length {
                        try Data(contentsOf:src,options:[.mappedIfSafe]).write(to:dst, options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
                    }
                }
                _ = try Engine.call(q, body: Disk.read(launch.revision + ".flow"))
                let v6 = q.ipv6 == true
                let network = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "172.29.18.2")
                network.mtu = 1400
                let ipv4 = NEIPv4Settings(addresses: ["172.29.18.1"], subnetMasks: ["255.255.255.252"])
                ipv4.includedRoutes = [.default()]
                network.ipv4Settings = ipv4
                // Keep the route when IPv6 forwarding is off. Drop those packets instead of bypassing the tunnel.
                let ipv6 = NEIPv6Settings(addresses: ["fd51:46:4c::1"], networkPrefixLengths: [126])
                ipv6.includedRoutes = [.default()]
                network.ipv6Settings = ipv6
                let dns = NEDNSSettings(servers: v6 ? ["172.29.18.2", "fd51:46:4c::2"] : ["172.29.18.2"])
                dns.matchDomains = [""]
                network.dnsSettings = dns
                self.setTunnelNetworkSettings(network) { error in
                    self.control.async {
                        guard self.valid(token) else { return }
                        if error != nil { self.started(Issue("bad_route")); return }
                        do {
                            let status = try Engine.call(CoreRequest("attach"))
                            guard status.running == true else { throw Issue("stack_failed") }
                            let monitor = NWPathMonitor()
                            self.monitor = monitor
                            monitor.pathUpdateHandler = { [weak provider = self] _ in
                                if provider?.valid(token) == true { _ = try? Engine.call(CoreRequest("reset")) }
                            }
                            monitor.start(queue: self.control)
                            self.read(token, ipv6: v6)
                            self.sender.async { self.write(token) }
                            self.started(nil)
                        } catch { self.started(error) }
                    }
                }
            } catch { self.started(error) }
        }
    }
    private func read(_ token: Int, ipv6: Bool) {
        guard valid(token) else { return }
        packetFlow.readPackets { [weak self] packets, _ in
            guard let self, self.valid(token) else { return }
            for p in packets {
                guard let first = p.first, ipv6 || first >> 4 != 6 else { continue }
                p.withUnsafeBytes { b in
                    _ = VFPush(UnsafeMutablePointer(mutating: b.bindMemory(to: UInt8.self).baseAddress), Int32(b.count))
                }
            }
            self.read(token, ipv6: ipv6)
        }
    }
    private func write(_ token: Int) {
        var buffer = [UInt8](repeating: 0, count: 65536)
        while valid(token) {
            let running: Bool = autoreleasepool {
                var packets: [Data] = []
                var families: [NSNumber] = []
                for i in 0..<32 {
                    let n = VFPull(&buffer, 65536, i == 0 ? 1 : 0)
                    if n < 0 { return false }
                    if n == 0 { break }
                    packets.append(Data(buffer.prefix(Int(n))))
                    families.append(NSNumber(value: buffer[0] >> 4 == 6 ? AF_INET6 : AF_INET))
                }
                if !packets.isEmpty && valid(token) {
                    _ = packetFlow.writePackets(packets, withProtocols: families)
                }
                return true
            }
            if !running { break }
        }
    }
    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        control.async {
            self.reset(false)
            self.monitor?.cancel()
            self.monitor = nil
            if self.startReply != nil { self.started(Issue("cancelled")) }
            _ = try? Engine.call(CoreRequest("stop"))
            completionHandler()
        }
    }
    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        // The containing app can query and steer this session. It cannot send files or change the home directory.
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                var q = try JSONDecoder().decode(CoreRequest.self, from: messageData)
                guard ["mode","select","groups","connections","status","close","test","rules"].contains(q.op) else {
                    throw Issue("unsupported")
                }
                q.home = nil
                var result = try Engine.call(q)
                if q.op == "status" { result.revision = self.sessionRevision() }
                completionHandler?(try JSONEncoder().encode(result))
            } catch {
                Translations.refresh()
                completionHandler?(try? JSONEncoder().encode(Reply(failure: safeNotice(error))))
            }
        }
    }
    override func sleep(completionHandler: @escaping () -> Void) { completionHandler() }
    override func wake() { control.async { _ = try? Engine.call(CoreRequest("reset")) } }
}
