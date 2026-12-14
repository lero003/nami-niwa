import CoreWLAN
import GardenCore
import Observation
import Foundation

enum Input: String, CaseIterable {
    case live = "実測"
    case demo = "デモ"
}

private actor Radio {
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

    func read() -> Result {
        guard let wifi = CWWiFiClient.shared().interface() else { return .unavailable("Wi-Fi を利用できません") }
        guard wifi.powerOn() else { return .unavailable("Wi-Fi がオフです") }
        guard wifi.interfaceMode() == .station, let channel = wifi.wlanChannel() else {
            return .unavailable("自宅の Wi-Fi に接続してください")
        }
        let band = [1: "2.4 GHz", 2: "5 GHz", 3: "6 GHz"][Int(channel.channelBand.rawValue)] ?? "Wi-Fi"
        let label = "\(band)  ·  ch \(channel.channelNumber)"
        let width = [1: 20, 2: 40, 3: 80, 4: 160][Int(channel.channelWidth.rawValue)]
        let mode = [1: "a", 2: "b", 3: "g", 4: "n", 5: "ac", 6: "ax", 7: "be"][Int(wifi.activePHYMode().rawValue)]
        let traffic = Traffic.read(interface: wifi.interfaceName)
        let link = Link(rate: wifi.transmitRate(), power: wifi.transmitPower(), width: width,
                        phy: mode.map { "802.11" + $0 }, received: traffic?.received, sent: traffic?.sent)
        guard let value = Reading(signal: wifi.rssiValue(), noise: wifi.noiseMeasurement(), channel: label, link: link) else {
            return .unavailable("受信強度を取得できません")
        }
        return .measured(value)
    }
}

@MainActor @Observable
final class Monitor {
    private let radio = Radio()
    private(set) var history = History(cadence: .live)
    private(set) var message: String? = "接続を確認中"
    private(set) var input: Input = .live
    private(set) var bands: String?
    private(set) var variation: Variation?
    private(set) var trial = Trial.ready
    var paused = false {
        didSet { if paused && trial.active { trial = .interrupted } }
    }

    func toggleTrial() {
        if trial.active { trial = .ready; return }
        guard !paused, input == .live, let current else { return }
        trial = .running(start: current.date, elapsed: 0)
    }
    private var demoIndex = 120
    private var generation = 0

    var current: Sample? { history.samples.last }

    func select(_ source: Input) {
        guard input != source else { return }
        generation += 1
        trial = .ready
        input = source
        paused = false
        demoIndex = 120
        history = source == .live ? History(cadence: .live) : .demo(until: Date())
        variation = history.variation
        message = source == .live ? "接続を確認中" : nil
    }

    func mark() { history.mark() }

    func run() async {
        guard !paused else { return }
        let token = generation
        if input == .live && bands == nil {
            bands = await radio.supportedBands()
        }
        do {
            while !Task.isCancelled, token == generation {
                if input == .live {
                    let result = await radio.read()
                    guard !Task.isCancelled, token == generation, !paused else { return }
                    switch result {
                    case .measured(let reading):
                        message = nil
                        history.append(reading, at: Date())
                        variation = history.variation
                        trial.advance(in: history)
                    case .unavailable(let reason):
                        message = reason
                        variation = nil
                        if trial.active { trial = .interrupted }
                        if current != nil { history = History(cadence: .live) }
                    }
                } else {
                    try await Task.sleep(for: .seconds(1))
                    guard !paused, token == generation else { return }
                    demoIndex += 1
                    history.append(.demo(demoIndex), at: Date())
                    variation = history.variation
                    continue
                }
                let rate = message == nil ? history.cadence.rawValue : 1
                try await Task.sleep(for: .milliseconds(1000 / rate))
            }
        } catch { /* SwiftUI cancels the task on pause, input change or window close. */ }
    }
}
