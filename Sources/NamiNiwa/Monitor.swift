import GardenCore
import Observation
import Foundation

enum Input: String, CaseIterable {
    case live = "実測"
    case demo = "デモ"
}

@MainActor @Observable
final class Monitor {
    private let radio = Radio()
    private(set) var history = History(cadence: .live)
    private(set) var message: String? = "接続を確認中"
    private(set) var input: Input = .live
    private(set) var bands: String?
    var measureTraffic = false
    private(set) var cache: BandCache?
    var field: BandField {
        guard let reading = current?.reading else { return BandField() }
        if input == .demo { return .demo(reading, second: demoIndex) }
        return BandField(reading, cache: cache)
    }

    // Cache refresh has its own clock. Changing the display cannot reset a trial.
    func refreshCache(enabled: Bool) async {
        guard enabled, input == .live, current != nil else { cache = nil; return }
        guard !paused else { return }
        while !Task.isCancelled {
            let snapshot = await radio.cachedBands()
            guard !Task.isCancelled, input == .live, current != nil, !paused else { return }
            cache = snapshot
            do { try await Task.sleep(for: .seconds(10)) }
            catch { return }
        }
    }
    private(set) var variation: Variation?
    private(set) var trial = Trial.ready
    private(set) var results: [TrialRecord] = []
    private(set) var cadence = History.Cadence.live
    var order = TrialOrder.stillWalk
    var paused = false {
        didSet {
            if paused {
                history.interrupt()
                if trial.active { trial = .interrupted }
            }
        }
    }

    func changeCadence(_ next: History.Cadence) {
        guard input == .live, !trial.active, cadence != next else { return }
        cadence = next
        history.setCadence(next)
        variation = nil
        generation += 1
    }

    func toggleTrial() {
        if trial.active { trial = .ready; return }
        guard !paused, input == .live, let current else { return }
        trial = .running(start: current.date, elapsed: 0)
    }

    private let demoLength = 1800
    private var demoIndex = 0
    private var generation = 0

    var current: Sample? { history.samples.last }

    func select(_ source: Input) {
        guard input != source else { return }
        generation += 1
        trial = .ready
        results = []
        input = source
        paused = false
        demoIndex = demoLength
        history = source == .live ? History(cadence: cadence) : .demo(until: Date(), length: demoLength)
        cache = nil
        variation = history.variation
        message = source == .live ? "接続を確認中" : nil
    }

    func mark() { history.mark() }

    private func record(_ reading: Reading) {
        let now = Date()
        history.append(reading, at: now)
        variation = history.variation
        guard case let .running(start, _) = trial else { return }
        trial.advance(in: history)
        if case let .finished(first, second) = trial {
            results.insert(TrialRecord(at: start, order: order, cadence: cadence,
                                       channel: reading.channel, first: first, second: second), at: 0)
            if results.count > 12 { results.removeLast() }
        }
    }

    func run() async {
        guard !paused else { return }
        let token = generation
        if input == .live && bands == nil { bands = await radio.supportedBands() }
        let clock = ContinuousClock()
        var deadline = clock.now
        do {
            while !Task.isCancelled, token == generation {
                if input == .live {
                    let includeTraffic = measureTraffic
                    let result = await radio.read(measureTraffic: includeTraffic)
                    guard includeTraffic == measureTraffic else { continue }
                    guard !Task.isCancelled, token == generation, !paused else { return }
                    switch result {
                    case .measured(let reading):
                        message = nil
                        record(reading)
                    case .unavailable(let reason):
                        message = reason
                        cache = nil
                        variation = nil
                        if trial.active { trial = .interrupted }
                        if current != nil { history = History(cadence: cadence) }
                    }
                } else {
                    try await Task.sleep(for: .seconds(1))
                    guard !paused, token == generation else { return }
                    demoIndex += 1
                    record(.demo(demoIndex))
                    continue
                }
                // Absolute deadlines avoid adding the read duration to every period.
                // Skip missed deadlines after sleep or a slow read instead of bursting.
                let period = Duration.milliseconds(message == nil ? 1000 / cadence.rawValue : 1000)
                deadline += period
                if deadline <= clock.now { deadline = clock.now + period }
                try await clock.sleep(until: deadline, tolerance: .milliseconds(1))
            }
        } catch { /* SwiftUI cancels the task on pause, rate change, mode change or close. */ }
    }
}
