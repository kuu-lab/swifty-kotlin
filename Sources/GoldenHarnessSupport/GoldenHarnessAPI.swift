import Foundation

public struct GoldenHarnessCase: Sendable {
    public let sourcePath: String
    public let basename: String
    public let spec: GoldenHarnessCaseSpec?
    public let specErrorDescription: String?
}

public struct GoldenHarnessBatchResult: Codable, Sendable {
    public let sourcePath: String
    public let resolvedProfile: String?
    public let output: String?
    public let errorDescription: String?

    public init(
        sourcePath: String,
        resolvedProfile: String? = nil,
        output: String?,
        errorDescription: String?
    ) {
        self.sourcePath = sourcePath
        self.resolvedProfile = resolvedProfile
        self.output = output
        self.errorDescription = errorDescription
    }
}

enum GoldenHarnessAPIError: Error, CustomStringConvertible {
    case unknownSuite(String)
    case invalidCaseSpec(String)

    var description: String {
        switch self {
        case let .unknownSuite(name):
            return "Unknown golden suite: \(name)"
        case let .invalidCaseSpec(details):
            return details
        }
    }
}

public enum GoldenHarness {
    static let stdlibLibraryEnvironmentKey = "KSWIFTK_GOLDEN_STDLIB_LIBRARY"

    public static func loadCasesOrCrash(suiteName: String) -> [GoldenHarnessCase] {
        do {
            return try GoldenHarnessCaseDiscovery.loadCases(suite: try suite(named: suiteName)).map {
                GoldenHarnessCase(
                    sourcePath: $0.sourcePath,
                    basename: $0.basename,
                    spec: $0.spec,
                    specErrorDescription: $0.specLoadError
                )
            }
        } catch {
            preconditionFailure("GoldenHarness case discovery failed for \(suiteName): \(error)")
        }
    }

    public static func render(
        suiteName: String,
        sourcePath: String,
        stdlibLibraryPath: String? = nil
    ) throws -> String {
        let resolvedSuite = try suite(named: suiteName)
        let caseFile = caseFile(sourcePath: sourcePath)
        do {
            try GoldenHarnessCaseDiscovery.validateCaseFile(
                caseFile,
                suite: resolvedSuite,
                requireExpectedGolden: false
            )
        } catch {
            throw GoldenHarnessAPIError.invalidCaseSpec(String(describing: error))
        }
        let spec = try validatedCaseSpec(caseFile, suite: resolvedSuite)
        let resolvedStdlibPath = stdlibLibraryPath ?? ProcessInfo.processInfo.environment[stdlibLibraryEnvironmentKey]
        if resolvedStdlibPath == nil, resolvedSuite == .sema || resolvedSuite == .diagnostics {
            warnAboutMissingStdlibLibraryPath(suite: resolvedSuite, sourcePath: sourcePath, caseSpec: spec)
        }
        let raw: String = switch resolvedSuite {
        case .lexer:
            try GoldenHarnessDump.dumpLexer(sourcePath: sourcePath)
        case .parser:
            try GoldenHarnessDump.dumpParser(sourcePath: sourcePath)
        case .sema:
            try GoldenHarnessDump.dumpSema(sourcePath: sourcePath, stdlibLibraryPath: resolvedStdlibPath, caseSpec: spec)
        case .diagnostics:
            try GoldenHarnessDump.dumpDiagnostics(sourcePath: sourcePath, stdlibLibraryPath: resolvedStdlibPath, caseSpec: spec)
        }
        return normalizedForComparison(suite: resolvedSuite, output: raw)
    }

    public static func resolvedStdlibProfile(forSourcePath sourcePath: String) -> GoldenStdlibProfile? {
        caseFile(sourcePath: sourcePath).spec?.stdlibProfile
    }

    /// A spec that fails to parse, or that carries `target=` outside the Sema
    /// suite, must fail the case rather than silently degrade to legacy
    /// output — that is exactly how a broken spec would otherwise mask the
    /// coverage it was added to provide.
    private static func validatedCaseSpec(
        _ caseFile: GoldenHarnessCaseFile,
        suite: GoldenHarnessGoldenSuite
    ) throws -> GoldenHarnessCaseSpec? {
        if let specLoadError = caseFile.specLoadError {
            throw GoldenHarnessAPIError.invalidCaseSpec(specLoadError)
        }
        guard let spec = caseFile.spec else {
            return nil
        }
        if !spec.targets.isEmpty, suite != .sema {
            throw GoldenHarnessAPIError.invalidCaseSpec(
                "\(caseFile.sourcePath): 'target' directives are only valid for the Sema suite, not \(suite.rawValue)"
            )
        }
        return spec
    }

    /// Bundled-source fallback (no artifact) compiles the stdlib `.kt` sources
    /// into the *same module* as `sourcePath`, unlike the artifact path where
    /// they are a separate imported module — so `internal` stdlib
    /// declarations that should be invisible across that module boundary
    /// resolve successfully instead, and RF-GOLDEN-002 symbol-origin
    /// classification sees different declSite metadata. This silently
    /// produces output that looks plausible but does not match what CI (which
    /// always sets `KSWIFTK_GOLDEN_STDLIB_LIBRARY`) renders — see
    /// `stdlibLibraryEnvironmentKey`'s doc comment. A prior investigation lost
    /// real time to exactly this when invoking `GoldenHarnessWorker` directly
    /// from a shell without the env var, so flag it instead of failing silent.
    /// Spec-carrying cases pin their profile explicitly: `.artifact` fails in
    /// the dump when the path is missing, and `source`/`no-stdlib` intend the
    /// non-artifact mode, so only spec-free (legacy implicit) cases warn.
    private static func warnAboutMissingStdlibLibraryPath(
        suite: GoldenHarnessGoldenSuite,
        sourcePath: String,
        caseSpec: GoldenHarnessCaseSpec?
    ) {
        guard caseSpec?.stdlibProfile == nil else {
            return
        }
        let message = """
        warning: \(stdlibLibraryEnvironmentKey) is not set; rendering \(suite.rawValue) for \
        \(sourcePath) via bundled-source stdlib compilation. This does not match CI's \
        artifact-based output for internal-visibility checks or symbol-origin classification \
        (RF-GOLDEN-002) — do not use this output to update a committed .golden file.\n
        """
        FileHandle.standardError.write(Data(message.utf8))
    }


    public static func renderBatch(
        suiteName: String,
        sourcePaths: [String],
        stdlibLibraryPath: String? = nil
    ) -> [GoldenHarnessBatchResult] {
        sourcePaths.map { sourcePath in
            do {
                return GoldenHarnessBatchResult(
                    sourcePath: sourcePath,
                    resolvedProfile: resolvedStdlibProfile(forSourcePath: sourcePath)?.rawValue,
                    output: try render(
                        suiteName: suiteName,
                        sourcePath: sourcePath,
                        stdlibLibraryPath: stdlibLibraryPath
                    ),
                    errorDescription: nil
                )
            } catch {
                return GoldenHarnessBatchResult(
                    sourcePath: sourcePath,
                    resolvedProfile: resolvedStdlibProfile(forSourcePath: sourcePath)?.rawValue,
                    output: nil,
                    errorDescription: String(describing: error)
                )
            }
        }
    }

    @discardableResult
    public static func persistIfUpdating(
        suiteName: String,
        sourcePath: String,
        actual: String
    ) throws -> Bool {
        try persistIfUpdating(
            suiteName: suiteName,
            sourcePath: sourcePath,
            actual: actual,
            updateMode: GoldenHarnessGoldenFileIO.isUpdateMode
        )
    }

    @discardableResult
    static func persistIfUpdating(
        suiteName: String,
        sourcePath: String,
        actual: String,
        updateMode: Bool
    ) throws -> Bool {
        let resolvedSuite = try suite(named: suiteName)
        let caseFile = caseFile(sourcePath: sourcePath)
        // Validate before normalizing or opening the output path. In
        // particular, an invalid/deleted spec must not be interpreted as a
        // spec-free case and overwrite the legacy `<name>.golden`.
        try GoldenHarnessCaseDiscovery.validateCaseFile(
            caseFile,
            suite: resolvedSuite,
            requireExpectedGolden: false
        )
        return try GoldenHarnessGoldenFileIO.persistIfUpdating(
            caseFile: caseFile,
            actual: stableOutputForPersistence(suiteName: suiteName, output: actual),
            updateMode: updateMode
        )
    }

    public static func loadExpectedGolden(sourcePath: String) throws -> String {
        let caseFile = caseFile(sourcePath: sourcePath)
        try GoldenHarnessCaseDiscovery.validateCaseFile(
            caseFile,
            requireExpectedGolden: true
        )
        return try GoldenHarnessGoldenFileIO.loadExpectedGolden(caseFile: caseFile)
    }

    public static func normalizedForComparison(suiteName: String, output: String) -> String {
        guard let suite = GoldenHarnessGoldenSuite(rawValue: suiteName) else {
            return output
        }
        return normalizedForComparison(suite: suite, output: output)
    }

    static func normalizedForComparison(suite: GoldenHarnessGoldenSuite, output: String) -> String {
        switch suite {
        case .sema:
            GoldenHarnessSemaComparisonNormalizer.normalize(output)
        case .diagnostics:
            GoldenHarnessDiagnosticsComparisonNormalizer.normalize(output)
        case .lexer, .parser:
            GoldenHarnessFileIDNormalizer.normalize(output)
        }
    }

    static func stableOutputForPersistence(suiteName: String, output: String) -> String {
        guard let suite = GoldenHarnessGoldenSuite(rawValue: suiteName) else {
            return output
        }
        return normalizedForComparison(suite: suite, output: output)
    }

    private static func suite(named suiteName: String) throws -> GoldenHarnessGoldenSuite {
        guard let suite = GoldenHarnessGoldenSuite(rawValue: suiteName) else {
            throw GoldenHarnessAPIError.unknownSuite(suiteName)
        }
        return suite
    }

    private static func caseFile(sourcePath: String) -> GoldenHarnessCaseFile {
        GoldenHarnessCaseFile(sourceURL: URL(fileURLWithPath: sourcePath))
    }

}

private enum GoldenHarnessFileIDNormalizer {
    // swiftlint:disable:next force_try
    private static let fileIDRegex = try! NSRegularExpression(pattern: "f\\d+:")

    static func normalize(_ output: String) -> String {
        let nsOutput = output as NSString
        let range = NSRange(location: 0, length: nsOutput.length)
        return fileIDRegex.stringByReplacingMatches(in: output, range: range, withTemplate: "f0:")
    }
}

private enum GoldenHarnessDiagnosticsComparisonNormalizer {
    // swiftlint:disable:next force_try
    private static let symbolReferenceRegex = try! NSRegularExpression(pattern: "(Class#|T#)(\\d+)")

    static func normalize(_ output: String) -> String {
        let nsOutput = output as NSString
        let range = NSRange(location: 0, length: nsOutput.length)
        let matches = symbolReferenceRegex.matches(in: output, range: range)
        guard !matches.isEmpty else {
            return output
        }

        var remappedIDs: [String: Int] = [:]
        for match in matches {
            let fullRange = match.range
            guard fullRange.location != NSNotFound else { continue }
            let key = nsOutput.substring(with: fullRange)
            if remappedIDs[key] == nil {
                remappedIDs[key] = remappedIDs.count
            }
        }

        let mutable = NSMutableString(string: output)
        for match in matches.reversed() {
            let prefixRange = match.range(at: 1)
            let fullRange = match.range
            guard prefixRange.location != NSNotFound,
                  fullRange.location != NSNotFound
            else { continue }
            let key = nsOutput.substring(with: fullRange)
            let prefix = nsOutput.substring(with: prefixRange)
            guard let newID = remappedIDs[key] else { continue }
            mutable.replaceCharacters(in: fullRange, with: "\(prefix)\(newID)")
        }
        return mutable as String
    }
}

private enum GoldenHarnessSemaComparisonNormalizer {
    // swiftlint:disable:next force_try
    private static let semaFileIDRegex = try! NSRegularExpression(pattern: "(\\bfile f)(\\d+)(?= package=)")
    // swiftlint:disable:next force_try
    private static let negativeSymbolReferenceRegex = try! NSRegularExpression(pattern: "(s-)(\\d+)")
    // swiftlint:disable:next force_try
    private static let syntheticScopeOrdinalRegex = try! NSRegularExpression(pattern: "(\\.\\$)(\\d+)(?=\\.)")
    // swiftlint:disable:next force_try
    private static let classScopeOrdinalRegex = try! NSRegularExpression(pattern: "(\\.\\$class)(\\d+)(?=\\.)")
    // swiftlint:disable:next force_try
    private static let tpScopeOrdinalRegex = try! NSRegularExpression(pattern: "(\\.\\$tp)(\\d+)(?=\\.)")
    // Multi-type-parameter variant of tpScopeOrdinalRegex: registerSyntheticNativeTopLevelFunction
    // discriminates value-parameter FQNames with all of a function's reified type-parameter raw
    // symbol IDs joined by "_" (e.g. `.$tp123_456.`) once it has 2+ type parameters. Each
    // underscore-separated number is its own process-local ID and is renumbered independently.
    // swiftlint:disable:next force_try
    private static let tpMultiValueScopeOrdinalRegex = try! NSRegularExpression(
        pattern: "(\\.\\$tp)((?:\\d+_)+\\d+)(?=\\.)"
    )
    // swiftlint:disable:next force_try
    private static let ifaceScopeOrdinalRegex = try! NSRegularExpression(pattern: "(\\.\\$iface)(\\d+)(?=\\.)")
    // Secondary-constructor local namespace: `$sec<ctorIndex>_<rawValue>`. ctorIndex is a stable,
    // source-order position (not process-local) and is kept as part of the literal prefix; only the
    // trailing rawValue is renumbered.
    // swiftlint:disable:next force_try
    private static let secScopeOrdinalRegex = try! NSRegularExpression(pattern: "(\\.\\$sec\\d+_)(\\d+)(?=\\.)")
    // swiftlint:disable:next force_try
    private static let localNameOrdinalRegex = try! NSRegularExpression(pattern: "(__local_)(\\d+)")
    // swiftlint:disable:next force_try
    private static let forVarOrdinalRegex = try! NSRegularExpression(pattern: "(__for_)(\\d+)")
    // swiftlint:disable:next force_try
    private static let destructuringOrdinalRegex = try! NSRegularExpression(pattern: "(__destructuring_)(\\d+)")
    // swiftlint:disable:next force_try
    private static let forDestructuringOrdinalRegex = try! NSRegularExpression(pattern: "(__for_destructuring_)(\\d+)")
    // swiftlint:disable:next force_try
    private static let tryOrdinalRegex = try! NSRegularExpression(pattern: "(__try_)(\\d+)")
    // swiftlint:disable:next force_try
    private static let whenOrdinalRegex = try! NSRegularExpression(pattern: "(__when_)(\\d+)")
    // swiftlint:disable:next force_try
    private static let localFunOrdinalRegex = try! NSRegularExpression(pattern: "(__localfun_)(\\d+)")
    // swiftlint:disable:next force_try
    private static let importedInlineOrdinalRegex = try! NSRegularExpression(pattern: "(__imported_inline_)(\\d+)")
    // swiftlint:disable:next force_try
    private static let fileOrdinalRegex = try! NSRegularExpression(pattern: "(file f)(\\d+)(?= package=)")
    // swiftlint:disable:next force_try
    private static let objectLiteralOrdinalRegex = try! NSRegularExpression(pattern: "(__ObjectLiteral_)(\\d+)(?=_)")
    // swiftlint:disable:next force_try
    private static let exprIDRegex = try! NSRegularExpression(pattern: "\\b(e@\\d+:\\d+)(?:#\\d+)?")

    static func normalize(_ output: String) -> String {
        var normalized = output
        normalized = rewriteExpressionIDs(in: normalized)
        normalized = rewriteOrdinalMatches(in: normalized, regex: semaFileIDRegex)
        normalized = rewriteOrdinalMatches(in: normalized, regex: classScopeOrdinalRegex)
        normalized = rewriteOrdinalMatches(in: normalized, regex: ifaceScopeOrdinalRegex)
        normalized = rewriteOrdinalMatches(in: normalized, regex: secScopeOrdinalRegex)
        normalized = rewriteOrdinalMatches(in: normalized, regex: tpMultiValueScopeOrdinalRegex)
        normalized = rewriteOrdinalMatches(in: normalized, regex: tpScopeOrdinalRegex)
        normalized = rewriteOrdinalMatches(in: normalized, regex: syntheticScopeOrdinalRegex)
        normalized = rewriteOrdinalMatches(in: normalized, regex: objectLiteralOrdinalRegex)
        normalized = rewriteOrdinalMatches(in: normalized, regex: localNameOrdinalRegex)
        normalized = rewriteOrdinalMatches(in: normalized, regex: forDestructuringOrdinalRegex)
        normalized = rewriteOrdinalMatches(in: normalized, regex: forVarOrdinalRegex)
        normalized = rewriteOrdinalMatches(in: normalized, regex: destructuringOrdinalRegex)
        normalized = rewriteOrdinalMatches(in: normalized, regex: tryOrdinalRegex)
        normalized = rewriteOrdinalMatches(in: normalized, regex: whenOrdinalRegex)
        normalized = rewriteOrdinalMatches(in: normalized, regex: localFunOrdinalRegex)
        normalized = rewriteOrdinalMatches(in: normalized, regex: importedInlineOrdinalRegex)
        normalized = rewriteOrdinalMatches(in: normalized, regex: negativeSymbolReferenceRegex)
        normalized = rewriteOrdinalMatches(in: normalized, regex: fileOrdinalRegex)
        return normalized
    }

    private static func rewriteExpressionIDs(in text: String) -> String {
        let nsText = text as NSString
        let range = NSRange(location: 0, length: nsText.length)
        let matches = exprIDRegex.matches(in: text, range: range)
        guard !matches.isEmpty else {
            return text
        }

        var remappedIDs: [String: [String: Int]] = [:]
        for match in matches {
            let baseRange = match.range(at: 1)
            let fullRange = match.range
            guard baseRange.location != NSNotFound,
                  fullRange.location != NSNotFound
            else {
                continue
            }
            let base = nsText.substring(with: baseRange)
            let full = nsText.substring(with: fullRange)
            var baseMap = remappedIDs[base, default: [:]]
            if baseMap[full] == nil {
                baseMap[full] = baseMap.count
            }
            remappedIDs[base] = baseMap
        }

        let mutable = NSMutableString(string: text)
        for match in matches.reversed() {
            let baseRange = match.range(at: 1)
            let fullRange = match.range
            guard baseRange.location != NSNotFound,
                  fullRange.location != NSNotFound
            else {
                continue
            }
            let base = nsText.substring(with: baseRange)
            let full = nsText.substring(with: fullRange)
            guard let newID = remappedIDs[base]?[full] else {
                continue
            }
            let replacement = newID == 0 ? base : "\(base)#\(newID)"
            mutable.replaceCharacters(in: fullRange, with: replacement)
        }
        return mutable as String
    }

    private static func rewriteOrdinalMatches(
        in text: String,
        regex: NSRegularExpression
    ) -> String {
        let nsText = text as NSString
        let range = NSRange(location: 0, length: nsText.length)
        let matches = regex.matches(in: text, range: range)
        guard !matches.isEmpty else {
            return text
        }

        var remappedIDs: [Int: Int] = [:]
        for match in matches {
            let valuesRange = match.range(at: 2)
            guard valuesRange.location != NSNotFound else { continue }
            for rawValue in nsText.substring(with: valuesRange).split(separator: "_") {
                guard let oldID = Int(rawValue) else { continue }
                if remappedIDs[oldID] == nil {
                    remappedIDs[oldID] = remappedIDs.count
                }
            }
        }

        let mutable = NSMutableString(string: text)
        for match in matches.reversed() {
            let prefixRange = match.range(at: 1)
            let valuesRange = match.range(at: 2)
            guard prefixRange.location != NSNotFound,
                  valuesRange.location != NSNotFound
            else {
                continue
            }
            let rawValues = nsText.substring(with: valuesRange).split(separator: "_")
            let newValues = rawValues.compactMap { rawValue -> String? in
                guard let oldID = Int(rawValue), let newID = remappedIDs[oldID] else { return nil }
                return String(newID)
            }
            guard newValues.count == rawValues.count else { continue }
            let prefix = nsText.substring(with: prefixRange)
            mutable.replaceCharacters(in: match.range, with: "\(prefix)\(newValues.joined(separator: "_"))")
        }
        return mutable as String
    }
}
