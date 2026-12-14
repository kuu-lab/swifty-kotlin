extension LeanParser {
    static func orderDiagnostics(_ diagnostics: [Diagnostic]) -> [Diagnostic]? {
        guard diagnostics.count > 1 else { return diagnostics }

        // Swift's String ordering and canonical equality define the ranks sent to Lean.
        var strings: Set<String> = []
        for diagnostic in diagnostics {
            strings.insert(diagnostic.code)
            strings.insert(diagnostic.message)
        }
        let ranks = Dictionary(uniqueKeysWithValues: strings.sorted().enumerated().map { (stringRank, string) in
            (string, UInt64(stringRank))
        })

        let signBit = UInt64(1) << 63
        var words: [UInt64] = []
        words.reserveCapacity(diagnostics.count * 6)
        for diagnostic in diagnostics {
            let location = diagnostic.primaryRange?.start
            words.append(location == nil ? 1 : 0)
            words.append(UInt64(bitPattern: Int64(location?.file.rawValue ?? 0)) ^ signBit)
            words.append(UInt64(bitPattern: Int64(location?.offset ?? 0)) ^ signBit)
            words.append(diagnostic.severity.sortRank)
            words.append(ranks[diagnostic.code]!)
            words.append(ranks[diagnostic.message]!)
        }

        guard let result = runScan(DiagnosticOrderInput(words: words)),
              result.indices.count == diagnostics.count
        else {
            return nil
        }
        var seen = [Bool](repeating: false, count: diagnostics.count)
        var ordered: [Diagnostic] = []
        ordered.reserveCapacity(diagnostics.count)
        for index in result.indices {
            guard index < UInt64(diagnostics.count), !seen[Int(index)] else { return nil }
            seen[Int(index)] = true
            ordered.append(diagnostics[Int(index)])
        }
        return ordered
    }
}
