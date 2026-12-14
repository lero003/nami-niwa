import CoreWLAN

/// Event payloads only name the interface. Never query the old or new network identifier.
final class LinkEvents: NSObject, CWEventDelegate {
    let changes = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    private let interface: String?

    init(interface: String?) { self.interface = interface }

    private func changed(_ name: String) {
        if interface == nil || interface == name { changes.continuation.yield(()) }
    }

    func linkDidChangeForWiFiInterface(withName interfaceName: String) { changed(interfaceName) }
    func bssidDidChangeForWiFiInterface(withName interfaceName: String) { changed(interfaceName) }
    func clientConnectionInterrupted() { changes.continuation.finish() }
    func clientConnectionInvalidated() { changes.continuation.finish() }
}

extension Monitor {
    func watchConnection() async {
        var delay = 1
        while !Task.isCancelled {
            let start = ContinuousClock.now
            let interrupted = await subscribe()
            guard !Task.isCancelled, interrupted else { return }
            notificationStatus = "再接続中"
            connectionChanged()
            if start.duration(to: .now) > .seconds(30) { delay = 1 }
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            delay = min(30, delay * 2)
        }
    }

    // A lost client ends the stream. An unsupported registration leaves polling alone.
    private func subscribe() async -> Bool {
        let client = CWWiFiClient.shared()
        let events = LinkEvents(interface: client.interface()?.interfaceName)
        client.delegate = events
        var registered: [CWEventType] = []
        for event in [CWEventType.bssidDidChange, .linkDidChange] {
            do {
                try client.startMonitoringEvent(with: event)
                registered.append(event)
            } catch {
                // Some signing configurations cannot subscribe. Polling remains independent.
                continue
            }
        }
        defer {
            if client.delegate as? LinkEvents === events {
                for event in registered { try? client.stopMonitoringEvent(with: event) }
                client.delegate = nil
            }
        }
        guard !registered.isEmpty else {
            notificationStatus = "利用不可（定期読み取りのみ）"
            return false
        }
        notificationStatus = registered.count == 2 ? "登録済み"
            : (registered.contains(.bssidDidChange) ? "接続先のみ" : "リンク状態のみ")
        for await _ in events.changes.stream {
            if Task.isCancelled { return false }
            connectionChanged()
        }
        return true
    }
}
