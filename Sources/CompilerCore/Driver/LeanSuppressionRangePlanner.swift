import Foundation

/// Planner for the suppression matching decision (KUU-4878): an entry applies
/// only when its range contains the diagnostic range within the same file and
/// its severity constraint is satisfied.
public enum LeanSuppressionRangePlanner {
    public struct Entry {
        public let file: Int
        public let startOffset: Int
        public let endOffset: Int
        /// 0 = unconstrained; otherwise the severity encoding.
        public let severityConstraint: UInt64

        public init(file: Int, startOffset: Int, endOffset: Int, severityConstraint: UInt64) {
            self.file = file
            self.startOffset = startOffset
            self.endOffset = endOffset
            self.severityConstraint = severityConstraint
        }
    }

    public static func severityEncoding(_ severity: DiagnosticSeverity) -> UInt64 {
        switch severity {
        case .error: return 1
        case .warning: return 2
        case .note: return 3
        case .info: return 4
        }
    }

    public static func applies(entries: [Entry], queryFile: Int, queryStart: Int, queryEnd: Int, querySeverity: UInt64) -> Bool {
        var input: [UInt64] = [
            UInt64(entries.count),
            UInt64(bitPattern: Int64(queryFile)),
            UInt64(bitPattern: Int64(queryStart)),
            UInt64(bitPattern: Int64(queryEnd)),
            querySeverity,
        ]
        for entry in entries {
            input.append(UInt64(bitPattern: Int64(entry.file)))
            input.append(UInt64(bitPattern: Int64(entry.startOffset)))
            input.append(UInt64(bitPattern: Int64(entry.endOffset)))
            input.append(entry.severityConstraint)
        }
        if let result = LeanParser.runScan(SuppressionRangeInput(words: input)), result.valid != 0 {
            return result.suppressed != 0
        }
        return fallback(entries: entries, queryFile: queryFile, queryStart: queryStart, queryEnd: queryEnd, querySeverity: querySeverity)
    }

    public static func fallback(entries: [Entry], queryFile: Int, queryStart: Int, queryEnd: Int, querySeverity: UInt64) -> Bool {
        entries.contains { entry in
            entry.file == queryFile
                && entry.startOffset <= queryStart
                && queryEnd <= entry.endOffset
                && (entry.severityConstraint == 0 || entry.severityConstraint == querySeverity)
        }
    }
}
