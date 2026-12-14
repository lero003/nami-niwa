import CoreWLAN

/// Event payloads only name the interface. Never query the old or new network identifier.
private final class LinkEvents: NSObject, CWEventDelegate {
    let changes = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    private let interface: String?

    init(interface: String?) { self.interface = interface }

    private func changed(_ name: String) {
        if interface == nil || interface == name { changes.continuation.yield(()) }
    }

    func linkDidChangeForWiFiInterface(withName interfaceName: String) { changed(interfaceName) }
    func bssidDidChangeForWiFiInterface(withName interfaceName: String) { changed(interfaceName) }
    func clientConnectionInterrupted() { changes.continuation.yield(()) }
    func clientConnectionInvalidated() { changes.continuation.yield(()) }
}

extension Monitor {
    func watchConnection() async {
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
        guard !registered.isEmpty else { return }
        for await _ in events.changes.stream {
            if Task.isCancelled { return }
            connectionChanged()
        }
    }
}
