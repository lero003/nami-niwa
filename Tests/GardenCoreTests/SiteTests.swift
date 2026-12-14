import Foundation
import Testing
@testable import GardenCore

private func trace(_ b: Bool) throws -> SiteTrace {
    try SiteTrace(csv: SiteTrace.exampleCSV(second: b))
}

@Test func markerSyncAndMissingBins() throws {
    let a = try trace(false), b = try trace(true)
    #expect(a.medianIntervalMS == 250 && b.medianIntervalMS == 100)
    #expect(a.breaks == 0 && b.breaks == 1)
    let utc = try SiteComparison(a,b)
    #expect(utc.offsetMS == 0 && utc.count == 58)
    let aligned = try SiteComparison(a,b,align: true)
    #expect(aligned.offsetMS == -1250 && aligned.count == 60)
    #expect(aligned.marksA == [12,48] && aligned.marksB == aligned.marksA)
    #expect(aligned.reference == 0..<10)
    #expect(aligned.commonCount == 56 && aligned.a.missing == 0 && aligned.b.missing == 4)
    #expect(aligned.b.values[32] != nil && aligned.b.values[37] != nil)
    for i in 33..<37 { #expect(aligned.b.shift(at: i) == nil && aligned.a.shift(at: i) != nil) }
    #expect(aligned.a.shift(at: 21)! < -4 && abs(aligned.b.shift(at: 21)!) < 1)
    #expect(aligned.b.shift(at: 41)! < -4 && abs(aligned.a.shift(at: 41)!) < 1)
    let other = try SiteComparison(a,b,align: true,markA: 1,markB: 1)
    #expect(aligned.offsetMS == other.offsetMS)
    let shifted = try SiteComparison(a,b,align: true,markA: 1,markB: 0)
    #expect(shifted.offsetMS == 34750)
}

@Test func ownRawExportRoundTripWithJitterAndMissingNoise() throws {
    var h = History(cadence: .live)
    for i in 0...240 {
        let r = Reading(signal: -76, noise: i == 50 ? 0 : -96, channel: "5 GHz  ·  ch 36")!
        let t = Double(i)/4 + (i%2 == 0 ? 0.0 : 0.003)
        h.append(r, at: Date(timeIntervalSince1970: 1_800_000_000 + t))
    }
    let csv = "\u{feff}" + h.csv(isDemo: true).replacingOccurrences(of: "\n", with: "\r\n")
    let a = try SiteTrace(csv: csv), b = try trace(false)
    let signal = try SiteComparison(a,b)
    #expect(signal.a.baseline == -76 && signal.a.missing == 0)
    let noise = try SiteComparison(a,b,metric: .noise)
    #expect(noise.a.missing == 1 && noise.a.shift(at: 12) == nil)
    let snr = try SiteComparison(a,b,metric: .snr)
    #expect(snr.a.baseline == 20 && snr.a.shift(at: 12) == nil)
    #expect(throws: SiteError.noMark) { try SiteComparison(a,b,align: true) }
}

@Test func invalidOrIncompatibleRecordsAreRejected() throws {
    let a = try trace(false)
    let csv = SiteTrace.exampleCSV(second: true)
    let real = try SiteTrace(csv: csv.replacingOccurrences(of: "demo,", with: "live,"))
    #expect(throws: SiteError.unmatchedSources) { try SiteComparison(a,real) }
    #expect(throws: SiteError.duplicate) { try SiteComparison(a,a) }
    #expect(throws: SiteError.format) { try SiteTrace(csv: "not a record") }
    #expect(throws: SiteError.aggregated) { try SiteTrace(csv: History().timeline.csv(isDemo: false)) }
    #expect(throws: SiteError.invalid(2)) { try SiteTrace(csv: csv.replacingOccurrences(of: "demo,", with: "bogus,")) }
    let rows = csv.split(separator: "\n")
    let duplicate = [rows[0],rows[1],rows[1]].joined(separator: "\n")
    #expect(throws: SiteError.unordered) { try SiteTrace(csv: duplicate) }
    let otherDay = try SiteTrace(csv: csv.replacingOccurrences(of: "2027-", with: "2028-"))
    #expect(throws: SiteError.noOverlap) { try SiteComparison(a,otherDay) }
}

@Test func noReferenceAcrossBreaks() throws {
    var h = History(cadence: .live)
    for i in 0...80 {
        if i % 16 == 0 { h.interrupt() }
        h.append(.demo(i), at: Date(timeIntervalSince1970: 1_800_000_000 + Double(i)/4))
    }
    let a = try SiteTrace(csv: h.csv(isDemo: true)), b = try trace(false)
    #expect(throws: SiteError.noReference) { try SiteComparison(a,b) }
}

@Test func pairedCSVPreservesGapsAndBothClocks() throws {
    let result = try SiteComparison(trace(false), trace(true), align: true)
    let lines = result.csv().split(separator: "\n")
    #expect(lines.count == 61)
    #expect(lines[1].contains("00.000Z,2027-01-15T08:00:01.250Z,mark,-1250,1,"))
    let missing = lines[35].split(separator: ",",omittingEmptySubsequences: false)
    #expect(missing.count == 12 && missing[0] == "demo")
    #expect(missing[7].isEmpty && missing[11].isEmpty && !missing[6].isEmpty)
    #expect(missing[5] == "0")
}
