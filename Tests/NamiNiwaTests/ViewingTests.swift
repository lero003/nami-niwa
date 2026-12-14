import Foundation
import Testing
import GardenCore
@testable import NamiNiwa

@Test @MainActor func linkBoundaryClearsBothHistoriesEvenOnTheSameChannel() {
    let monitor = Monitor()
    monitor.record(.demo(1))
    monitor.mark()
    monitor.toggleTrial()
    #expect(monitor.trial.active)
    monitor.connectionChanged()
    #expect(monitor.trial == .interrupted)
    #expect(monitor.current == nil)
    #expect(monitor.history.timeline.seconds.isEmpty)
    monitor.record(.demo(2))
    #expect(monitor.current?.noiseStep == nil)
    #expect(monitor.history.samples.count == 1)
}

@Test @MainActor func pauseDefersConnectionResetAndDemoIgnoresRealEvents() {
    let monitor = Monitor()
    monitor.record(.demo(1))
    monitor.paused = true
    monitor.connectionChanged()
    #expect(monitor.current != nil)
    monitor.paused = false
    #expect(monitor.current == nil)
    monitor.select(.demo)
    let demo = monitor.current?.date
    monitor.connectionChanged()
    #expect(monitor.current?.date == demo)
}

@Test @MainActor func trialStartsAtActionNotAtPreviousSample() {
    let monitor = Monitor()
    let before = Date()
    monitor.record(.demo(1), at: before.addingTimeInterval(-0.7))
    monitor.toggleTrial()
    guard case .running(let start, _) = monitor.trial else {
        Issue.record("Expected a running trial")
        return
    }
    #expect(start >= before && start <= Date())
}

@Test func reducedSceneDoesNotChangeAtSampleRate() {
    var first = SceneSettings(reduced: true, sampleDate: Date(), waves: [SIMD4(repeating: 1)],
                              orbit: SIMD4(0, 1, 0, 2), connections: [SIMD4(0,0,-1,1)])
    let frame = first.display
    first.sampleDate = Date().addingTimeInterval(0.05)
    first.signal = 1
    first.noise = 0.87
    first.variation = 0.8
    first.change = 1
    first.orbit?.y = 0.5
    first.connections[0].w = 0.5
    #expect(frame == first.display)
    #expect(frame.still && frame.waves.isEmpty)
    first.pitch += 0.2
    #expect(frame != first.display)
}

@Test @MainActor func cadenceChangeInTheSameSecondDoesNotBlendSummaries() throws {
    let monitor = Monitor()
    let date = Date(timeIntervalSince1970: 1_790_000_000)
    monitor.record(.demo(1), at: date)
    monitor.changeCadence(.rapid)
    monitor.record(.demo(2), at: date.addingTimeInterval(0.15))
    let second = try #require(monitor.history.timeline.seconds.last)
    #expect(second.followsGap && second.signal.count == 1)
    #expect(monitor.history.timing == nil)
}
