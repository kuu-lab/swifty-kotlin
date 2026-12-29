import Foundation

public final class PhaseTimer {
    public struct PhaseRecord {
        public let name: String
        public let startTime: UInt64
        public let endTime: UInt64
        public let subRecords: [PhaseRecord]

        /// Sum of disjoint invocation durations for an accumulated record.
        /// Its timestamps span the first through last invocation, including gaps.
        public let accumulatedDurationNanos: UInt64?

        public var durationNanos: UInt64 {
            accumulatedDurationNanos ?? (endTime - startTime)
        }

        public var durationMs: Double {
            Double(durationNanos) / 1_000_000.0
        }

        public init(
            name: String, startTime: UInt64, endTime: UInt64,
            subRecords: [PhaseRecord] = [], accumulatedDurationNanos: UInt64? = nil
        ) {
            self.name = name
            self.startTime = startTime
            self.endTime = endTime
            self.subRecords = subRecords
            self.accumulatedDurationNanos = accumulatedDurationNanos
        }
    }

    private let lock = NSLock()
    private let progressSink: ((String) -> Void)?
    private var records: [PhaseRecord] = []
    private var currentPhaseName: String?
    private var currentPhaseStart: UInt64 = 0
    private var currentSubRecords: [PhaseRecord] = []

    private struct SubPhase {
        let name: String
        let startTime: UInt64
        var records: [PhaseRecord] = []
    }

    private var subPhaseStack: [SubPhase] = []
    private var accumulatedRecords: [PhaseRecord] = []
    private var activeAccumulations: [String: Int] = [:]

    public init() {
        if ProcessInfo.processInfo.environment["KSWIFTK_TIME_PHASES_STREAM"] == "1" {
            progressSink = { FileHandle.standardError.write(Data($0.utf8)) }
        } else {
            progressSink = nil
        }
    }

    /// Test hook for observing synchronous progress without redirecting stderr.
    init(progressSink: ((String) -> Void)?) {
        self.progressSink = progressSink
    }

    // Called under the timer lock, so progress lines retain the same order as
    // recorded scopes. Do not stream accumulated per-invocation hot paths.
    private func emitProgress(_ event: String, name: String, timestamp: UInt64, startTime: UInt64? = nil) {
        guard let progressSink, let phase = currentPhaseName else { return }
        let elapsed = startTime.map { String(timestamp - $0) } ?? "-"
        progressSink("kswiftk-phase\t\(event)\t\(phase)\t\(name)\t\(timestamp)\t\(elapsed)\n")
    }

    private func beginMeasuredSubPhase(_ name: String, startTime: UInt64) {
        guard progressSink != nil else { return }
        lock.lock()
        defer { lock.unlock() }
        emitProgress("subphase-begin", name: name, timestamp: startTime)
    }

    public func beginPhase(_ name: String) {
        lock.lock()
        defer { lock.unlock() }
        currentPhaseName = name
        currentPhaseStart = DispatchTime.now().uptimeNanoseconds
        currentSubRecords = []
        subPhaseStack = []
        accumulatedRecords = []
        activeAccumulations = [:]
        emitProgress("phase-begin", name: name, timestamp: currentPhaseStart)
    }

    public func endPhase() {
        lock.lock()
        defer { lock.unlock() }
        guard let name = currentPhaseName else { return }
        let endTime = DispatchTime.now().uptimeNanoseconds
        records.append(PhaseRecord(
            name: name,
            startTime: currentPhaseStart,
            endTime: endTime,
            subRecords: currentSubRecords + accumulatedRecords
        ))
        emitProgress("phase-end", name: name, timestamp: endTime, startTime: currentPhaseStart)
        currentPhaseName = nil
        currentSubRecords = []
        accumulatedRecords = []
    }

    public func recordSubPhase(_ name: String, startTime: UInt64, endTime: UInt64) {
        lock.lock()
        defer { lock.unlock() }
        appendSubRecord(PhaseRecord(name: name, startTime: startTime, endTime: endTime))
        emitProgress("subphase-end", name: name, timestamp: endTime, startTime: startTime)
    }


    private func appendSubRecord(_ record: PhaseRecord) {
        guard currentPhaseName != nil else { return }
        if subPhaseStack.isEmpty {
            currentSubRecords.append(record)
        } else {
            subPhaseStack[subPhaseStack.count - 1].records.append(record)
        }
    }

    private func appendAccumulatedRecord(name: String, startTime: UInt64, endTime: UInt64, duration: UInt64) {
        if let index = accumulatedRecords.firstIndex(where: { $0.name == name }) {
            let previous = accumulatedRecords[index]
            accumulatedRecords[index] = PhaseRecord(
                name: name, startTime: previous.startTime,
                endTime: endTime, accumulatedDurationNanos: previous.durationNanos + duration
            )
        } else {
            accumulatedRecords.append(PhaseRecord(
                name: name, startTime: startTime, endTime: endTime,
                accumulatedDurationNanos: duration
            ))
        }
    }

    fileprivate func measure<Result>(
        _ name: String,
        accumulating: Bool,
        attributingAccumulationToCurrentSubPhase: Bool = false,
        _ body: () throws -> Result
    ) rethrows -> Result {
        lock.lock()
        guard currentPhaseName != nil else {
            lock.unlock()
            return try body()
        }
        if accumulating {
            let depth = activeAccumulations[name, default: 0]
            activeAccumulations[name] = depth + 1
            let attributedName = attributingAccumulationToCurrentSubPhase
                ? subPhaseStack.last.map { "\(name).\($0.name)" }
                : nil
            lock.unlock()
            let start = DispatchTime.now().uptimeNanoseconds
            defer {
                let end = DispatchTime.now().uptimeNanoseconds
                let duration = end - start
                lock.lock()
                let updated = (activeAccumulations[name] ?? 1) - 1
                if updated <= 0 {
                    activeAccumulations.removeValue(forKey: name)
                } else {
                    activeAccumulations[name] = updated
                }
                appendAccumulatedRecord(name: name, startTime: start, endTime: end, duration: duration)
                if let attributedName {
                    appendAccumulatedRecord(
                        name: attributedName, startTime: start, endTime: end, duration: duration
                    )
                }
                lock.unlock()
            }
            return try body()
        }
        let start = DispatchTime.now().uptimeNanoseconds
        subPhaseStack.append(SubPhase(name: name, startTime: start))
        emitProgress("subphase-begin", name: name, timestamp: start)
        lock.unlock()
        defer {
            let end = DispatchTime.now().uptimeNanoseconds
            lock.lock()
            if !subPhaseStack.isEmpty {
                let scope = subPhaseStack.removeLast()
                appendSubRecord(PhaseRecord(
                    name: scope.name, startTime: scope.startTime,
                    endTime: end, subRecords: scope.records
                ))
                emitProgress("subphase-end", name: scope.name, timestamp: end, startTime: scope.startTime)
            }
            lock.unlock()
        }
        return try body()
    }


    public static func measureSubPhase<T>(
        _ name: String,
        timer: PhaseTimer?,
        _ body: () throws -> T
    ) rethrows -> T {
        guard let timer else { return try body() }
        let start = DispatchTime.now().uptimeNanoseconds
        timer.beginMeasuredSubPhase(name, startTime: start)
        defer {
            timer.recordSubPhase(name, startTime: start, endTime: DispatchTime.now().uptimeNanoseconds)
        }
        return try body()
    }

    public var phaseRecords: [PhaseRecord] {
        records
    }

    public var totalNanos: UInt64 {
        records.reduce(0) { $0 + $1.durationNanos }
    }

    public var totalMs: Double {
        Double(totalNanos) / 1_000_000.0
    }


    private func pad(_ text: String, to width: Int) -> String {
        text + String(repeating: " ", count: max(0, width - text.count))
    }

    public func printSummary() {
        FileHandle.standardError.write(Data(summary().utf8))
    }

    func summary() -> String {
        let total = totalMs
        func labelWidth(_ record: PhaseRecord, depth: Int) -> Int {
            record.subRecords.reduce(record.name.count + depth * 2) { width, child in
                max(width, labelWidth(child, depth: depth + 1))
            }
        }
        let width = records.reduce(24) { max($0, labelWidth($1, depth: 0)) }
        let separator = String(repeating: "-", count: width + 22) + "\n"
        var output = "===== Phase Timing Summary =====\n"
        output += "\(pad("Phase", to: width)) \(pad("Time (ms)", to: 10)) \(pad("%", to: 8))\n"
        output += separator
        func append(_ record: PhaseRecord, depth: Int) {
            let label = String(repeating: " ", count: depth * 2) + record.name
            let pct = total > 0 ? record.durationMs / total * 100 : 0
            output += "\(pad(label, to: width)) \(String(format: "%10.2f", record.durationMs)) \(String(format: "%7.1f%%", pct))\n"
            for child in record.subRecords { append(child, depth: depth + 1) }
        }
        for record in records { append(record, depth: 0) }
        output += separator
        output += "\(pad("TOTAL", to: width)) \(String(format: "%10.2f", total)) \(String(format: "%7.1f%%", 100.0))\n"
        return output
    }
}

package func withSubPhaseTiming<Result>(
    _ name: @autoclosure () -> String,
    timer: PhaseTimer?,
    accumulating: Bool = false,
    attributingAccumulationToCurrentSubPhase: Bool = false,
    _ body: () throws -> Result
) rethrows -> Result {
    guard let timer else { return try body() }
    return try timer.measure(
        name(), accumulating: accumulating,
        attributingAccumulationToCurrentSubPhase: attributingAccumulationToCurrentSubPhase,
        body
    )
}
