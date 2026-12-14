import CoreWLAN
#if !RATE_BENCHMARK
import GardenCore
#endif

actor Radio {
    enum Result: Sendable {
        case measured(Reading)
        case unavailable(String)
    }

    func supportedBands() -> String? {
        guard let channels = CWWiFiClient.shared().interface()?.supportedWLANChannels() else { return nil }
        let bands = Set(channels.map { Int($0.channelBand.rawValue) })
        let labels = bands.sorted().compactMap { [1: "2.4", 2: "5", 3: "6"][$0] }
        return labels.isEmpty ? nil : labels.joined(separator: " / ") + " GHz"
    }

    // Read only what macOS has already cached. Never trigger a scan or read identifiers.
    func cachedBands() -> BandCache? {
        guard let rows = CWWiFiClient.shared().interface()?.cachedScanResults() else { return nil }
        var cache = BandCache()
        for row in rows {
            guard let channel = row.wlanChannel else { continue }
            cache.add(band: RadioBand(rawValue: Int(channel.channelBand.rawValue)), signal: row.rssiValue,
                      noise: row.noiseMeasurement)
        }
        return cache
    }

    func read(measureTraffic: Bool) -> Result {
        guard let wifi = CWWiFiClient.shared().interface() else { return .unavailable("Wi-Fi を利用できません") }
        guard wifi.powerOn() else { return .unavailable("Wi-Fi がオフです") }
        guard wifi.interfaceMode() == .station, let channel = wifi.wlanChannel() else {
            return .unavailable("自宅の Wi-Fi に接続してください")
        }
        let band = RadioBand(rawValue: Int(channel.channelBand.rawValue))
        let label = "\(band?.label ?? "Wi-Fi")  ·  ch \(channel.channelNumber)"
        let width = [1: 20, 2: 40, 3: 80, 4: 160][Int(channel.channelWidth.rawValue)]
        let mode = [1: "a", 2: "b", 3: "g", 4: "n", 5: "ac", 6: "ax", 7: "be"][Int(wifi.activePHYMode().rawValue)]
        let traffic = measureTraffic ? Traffic.read(interface: wifi.interfaceName) : nil
        let link = Link(rate: wifi.transmitRate(), power: wifi.transmitPower(), width: width,
                        phy: mode.map { "802.11" + $0 }, counters: traffic)
        guard let value = Reading(signal: wifi.rssiValue(), noise: wifi.noiseMeasurement(), channel: label, band: band, link: link) else {
            return .unavailable("受信強度を取得できません")
        }
        return .measured(value)
    }
}
