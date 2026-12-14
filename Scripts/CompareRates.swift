import Darwin
import Foundation

// Local, read-only probe. Report aggregated results without network identifiers.
@main
struct CompareRates {
    static func energy() -> UInt64? {
        var info = rusage_info_v6()
        let status = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V6, $0)
            }
        }
        return status == 0 && info.ri_energy_nj > 0 ? info.ri_energy_nj : nil
    }

    static func main() async throws {
        let radio = Radio()
        let clock = ContinuousClock()
        let seconds = 12
        print("Hz   n  mean_ms  missing  changes/s  longest_same_s  CPU%  mW_est  kB/s  band")
        for hz in [1,4,10,20,20,10,4,1] {
            let begin = clock.now
            let cpu = Darwin.clock()
            let initial = energy()
            var channel: String?
            var last: Reading?
            var sameSince = 0.0, longest = 0.0, end = 0.0, bytes = 0.0, valid = 0.0
            var count = 0, changes = 0
            for tick in 0...seconds*hz {
                let deadline = begin.advanced(by: .milliseconds(1000*tick/hz))
                try await clock.sleep(until: deadline, tolerance: .milliseconds(1))
                if clock.now > deadline.advanced(by: .milliseconds(1000/hz)) { continue }
                guard case let .measured(reading) = await radio.read(measureTraffic: true),
                      channel == nil || channel == reading.channel else {
                    print("Connection unavailable or changed. Stopping.")
                    return
                }
                channel = reading.channel
                let delta = begin.duration(to: clock.now).components
                let time = Double(delta.seconds) + Double(delta.attoseconds)/1e18
                if let old = last {
                    if reading.signal != old.signal {
                        changes += 1
                        sameSince = time
                    }
                    if let speed = reading.link.bytesPerSecond(since: old.link, interval: time-end) {
                        bytes += speed*(time-end)
                        valid += time-end
                    }
                }
                longest = max(longest, time-sameSince)
                last = reading
                count += 1
                end = time
            }
            let usage = Double(Darwin.clock()-cpu)/Double(CLOCKS_PER_SEC)/end*100
            var power = "—"
            if let initial, let final = energy(), final > initial {
                power = String(format:"%.2f",Double(final-initial)/end/1e6)
            }
            let traffic = valid > 0 ? String(format:"%.1f",bytes/valid/1000) : "—"
            print(String(format:"%2d %3d %7.2f %3d %6.2f %6.2f %5.2f",hz,count,end*1000/Double(max(1,count-1)),seconds*hz+1-count,Double(changes)/end,longest,usage),power,traffic,channel?.components(separatedBy:"  ").first ?? "—")
        }
    }
}
