import Darwin

// Read only the Mac's own Wi-Fi interface totals. Do not retain interface
// addresses, examine packet contents or generate measurement traffic.
struct Traffic {
    let received: UInt32
    let sent: UInt32

    static func read(interface: String?) -> Traffic? {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard let interface, getifaddrs(&head) == 0, let first = head else { return nil }
        defer { freeifaddrs(first) }
        var pointer = head
        while let row = pointer?.pointee {
            pointer = row.ifa_next
            guard row.ifa_addr?.pointee.sa_family == UInt8(AF_LINK),
                  String(cString: row.ifa_name) == interface,
                  let counters = row.ifa_data?.assumingMemoryBound(to: if_data.self).pointee else { continue }
            return Traffic(received: counters.ifi_ibytes, sent: counters.ifi_obytes)
        }
        return nil
    }
}
