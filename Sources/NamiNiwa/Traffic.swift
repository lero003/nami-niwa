import Darwin
#if !RATE_BENCHMARK
import GardenCore
#endif

enum Traffic {
    // Query only the Wi-Fi interface. Skip address messages, never inspect packets.
    static func read(interface: String?) -> Counters? {
        guard let interface else { return nil }
        let index = if_nametoindex(interface)
        guard index > 0 else { return nil }
        var route = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, Int32(index)]
        var length = 0
        guard sysctl(&route, 6, nil, &length, nil, 0) == 0, length > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: length)
        return bytes.withUnsafeMutableBytes { raw -> Counters? in
            guard sysctl(&route, 6, raw.baseAddress, &length, nil, 0) == 0, length <= raw.count else { return nil }
            var offset = 0
            while offset + 4 <= length {
                let size = Int(raw.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
                guard size >= 4, offset + size <= length else { return nil }
                if raw[offset + 3] == UInt8(RTM_IFINFO2), size >= MemoryLayout<if_msghdr2>.size {
                    let message = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    if message.ifm_index == index {
                        let d = message.ifm_data
                        return Counters(rx: d.ifi_ibytes, tx: d.ifi_obytes, packetsIn: d.ifi_ipackets,
                                        packetsOut: d.ifi_opackets, errorsIn: d.ifi_ierrors,
                                        errorsOut: d.ifi_oerrors, drops: d.ifi_iqdrops)
                    }
                }
                offset += size
            }
            return nil
        }
    }
}
