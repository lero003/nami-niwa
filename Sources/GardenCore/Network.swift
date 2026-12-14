import Foundation

public struct Counters: Equatable, Sendable {
    public let rx, tx, packetsIn, packetsOut, errorsIn, errorsOut, drops: UInt64

    public init(rx: UInt64, tx: UInt64, packetsIn: UInt64, packetsOut: UInt64,
                errorsIn: UInt64, errorsOut: UInt64, drops: UInt64) {
        self.rx = rx
        self.tx = tx
        self.packetsIn = packetsIn
        self.packetsOut = packetsOut
        self.errorsIn = errorsIn
        self.errorsOut = errorsOut
        self.drops = drops
    }

    // Subtract before conversion to preserve small changes even above 2^53.
    public func change(since old: Self, interval: Double) -> Flow? {
        guard interval > 0, interval <= 3, rx >= old.rx, tx >= old.tx,
              packetsIn >= old.packetsIn, packetsOut >= old.packetsOut,
              errorsIn >= old.errorsIn, errorsOut >= old.errorsOut, drops >= old.drops else { return nil }
        return Flow(rx: Double(rx-old.rx)/interval, tx: Double(tx-old.tx)/interval,
                    packetsIn: Double(packetsIn-old.packetsIn)/interval,
                    packetsOut: Double(packetsOut-old.packetsOut)/interval,
                    errorsIn: errorsIn-old.errorsIn, errorsOut: errorsOut-old.errorsOut, drops: drops-old.drops)
    }
}

public struct Flow: Equatable, Sendable {
    public let rx, tx, packetsIn, packetsOut: Double
    public let errorsIn, errorsOut, drops: UInt64
    public var fault: Bool { errorsIn > 0 || errorsOut > 0 || drops > 0 }
    // Combined bytes per second, on a logarithmic scale up to 10 MB/s.
    public var volumeLight: Float { Float(min(1, log1p(rx + tx)/log(10_000_001))) }
    public var brightness: Float { Float(min(1, log1p(packetsIn + packetsOut)/log(1001))) }
}

public struct Link: Equatable, Sendable {
    public let rate: Double?
    public let power: Int?
    public let width: Int?
    public let phy: String?
    public let counters: Counters?

    public init(rate: Double = 0, power: Int = 0, width: Int? = nil, phy: String? = nil,
                counters: Counters? = nil) {
        self.rate = rate.isFinite && rate > 0 ? rate : nil
        self.power = power > 0 ? power : nil
        self.width = width
        self.phy = phy
        self.counters = counters
    }

    public func flow(since prior: Link, interval: Double) -> Flow? {
        guard let previous = prior.counters else { return nil }
        return counters?.change(since: previous, interval: interval)
    }

    public func bytesPerSecond(since prior: Link, interval: Double) -> Double? {
        flow(since: prior, interval: interval).map { $0.rx + $0.tx }
    }
}
