import Foundation

public struct GoldenHarnessCase: Sendable {
    public let sourcePath: String
    public let basename: String
    public let spec: GoldenHarnessCaseSpec?
    public let specErrorDescription: String?

    init(_ caseFile: GoldenHarnessCaseFile) {
        sourcePath = caseFile.sourcePath
        basename = caseFile.basename
        spec = caseFile.spec
        specErrorDescription = caseFile.specLoadError
    }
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
            return try GoldenHarnessCaseDiscovery.loadCases(suite: try suite(named: suiteName)).map(GoldenHarnessCase.init)
        } catch {
            preconditionFailure("GoldenHarness case discovery failed for \(suiteName): \(error)")
        }
    }

    public static func render(
        suiteName: String,
        sourcePath: String,
        stdlibLibraryPath: String? = nil
    ) throws -> String {
        try render(
            suite: suite(named: suiteName),
            sourcePath: sourcePath,
            caseFile: caseFile(sourcePath: sourcePath),
            stdlibLibraryPath: stdlibLibraryPath
        )
    }

    private static func render(
        suite resolvedSuite: GoldenHarnessGoldenSuite,
        sourcePath: String,
        caseFile: GoldenHarnessCaseFile,
        stdlibLibraryPath: String?,
        indexedGoldens: [String: [URL]]? = nil
    ) throws -> String {
        do {
            try GoldenHarnessCaseDiscovery.validateCaseFile(
                caseFile,
                suite: resolvedSuite,
                requireExpectedGolden: false,
                indexedGoldens: indexedGoldens
            )
        } catch {
            throw GoldenHarnessAPIError.invalidCaseSpec(String(describing: error))
        }
        let spec = caseFile.spec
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

    /// Bundled-source fallback (no artifact) compiles the stdlib `.kt` sources
    /// into the *same module* as `sourcePath`, unlike the artifact path where
    /// they are a separate imported module — so `internal` stdlib
    /// declarations that should be invisible across that module boundary
    /// resolve successfully instead, and RF-GOLDEN-002 symbol-origin
    /// classification sees different declSite metadata. This silently
    /// produces output that looks plausible but does not match what CI (which
    /// always sets `KSWIFTK_GOLDEN_STDLIB_LIBRARY`) renders — so flag it
    /// instead of failing silently when invoked without an artifact path.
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


    /// Render a read-only batch; callers should keep sibling golden filenames
    /// stable for the duration of this call.
    public static func renderBatch(
        suiteName: String,
        sourcePaths: [String],
        stdlibLibraryPath: String? = nil
    ) -> [GoldenHarnessBatchResult] {
        // A batch renders a static corpus without writing goldens. Reuse only
        // successful directory snapshots within this call; case specs are still
        // read individually and ad-hoc validation/persistence list afresh.
        var directoryIndexes: [URL: [String: [URL]]] = [:]
        return sourcePaths.map { sourcePath in
            let caseFile = caseFile(sourcePath: sourcePath)
            let profile = caseFile.spec?.stdlibProfile.rawValue
            do {
                let resolvedSuite = try suite(named: suiteName)
                let directory = caseFile.sourceURL.deletingLastPathComponent()
                let indexedGoldens: [String: [URL]]
                if let cached = directoryIndexes[directory] {
                    indexedGoldens = cached
                } else if let index = GoldenHarnessCaseDiscovery.profileGoldenIndex(in: directory) {
                    directoryIndexes[directory] = index
                    indexedGoldens = index
                } else {
                    // Preserve best-effort ad-hoc validation; retry a failed
                    // listing for a later case rather than caching failure.
                    indexedGoldens = [:]
                }
                return GoldenHarnessBatchResult(
                    sourcePath: sourcePath,
                    resolvedProfile: profile,
                    output: try render(
                        suite: resolvedSuite,
                        sourcePath: sourcePath,
                        caseFile: caseFile,
                        stdlibLibraryPath: stdlibLibraryPath,
                        indexedGoldens: indexedGoldens
                    ),
                    errorDescription: nil
                )
            } catch {
                return GoldenHarnessBatchResult(
                    sourcePath: sourcePath,
                    resolvedProfile: profile,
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
            actual: normalizedForComparison(suite: resolvedSuite, output: actual),
            updateMode: updateMode
        )
    }

    public static func loadExpectedGolden(sourcePath: String) throws -> String {
        let caseFile = caseFile(sourcePath: sourcePath)
        try GoldenHarnessCaseDiscovery.validateCaseFile(
            caseFile,
            requireExpectedGolden: true
        )
        return try String(contentsOf: caseFile.goldenURL, encoding: .utf8)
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
        var remappedIDs: [String: Int] = [:]
        return GoldenHarnessMatchRewriter.rewrite(output, regex: symbolReferenceRegex) { text, match in
            let prefixRange = match.range(at: 1)
            let key = text.substring(with: match.range)
            let id = remappedIDs[key, default: remappedIDs.count]
            remappedIDs[key] = id
            return "\(text.substring(with: prefixRange))\(id)"
        }
    }
}

private enum GoldenHarnessSemaComparisonNormalizer {
    private static let ordinalRegexes = [
        "(\\bfile f)(\\d+)(?= package=)",
        "(\\.\\$class)(\\d+)(?=\\.)",
        "(\\.\\$iface)(\\d+)(?=\\.)",
        // Secondary-constructor local namespace: `$sec<ctorIndex>_<rawValue>`. ctorIndex is a stable,
        // source-order position (not process-local) and is kept as part of the literal prefix; only the
        // trailing rawValue is renumbered.
        "(\\.\\$sec\\d+_)(\\d+)(?=\\.)",
        // Multi-type-parameter variant of the type parameter pattern: registerSyntheticNativeTopLevelFunction
        // discriminates value-parameter FQNames with all of a function's reified type-parameter raw
        // symbol IDs joined by "_" (e.g. `.$tp123_456.`) once it has 2+ type parameters. Each
        // underscore-separated number is its own process-local ID and is renumbered independently.
        "(\\.\\$tp)((?:\\d+_)+\\d+)(?=\\.)",
        "(\\.\\$tp)(\\d+)(?=\\.)",
        "(\\.\\$)(\\d+)(?=\\.)",
        "(__ObjectLiteral_)(\\d+)(?=_)",
        "(__local_)(\\d+)",
        "(__for_destructuring_)(\\d+)",
        "(__for_)(\\d+)",
        "(__destructuring_)(\\d+)",
        "(__try_)(\\d+)",
        "(__when_)(\\d+)",
        "(__localfun_)(\\d+)",
        "(__imported_inline_)(\\d+)",
        "(s-)(\\d+)",
        "(file f)(\\d+)(?= package=)",
    ].map { try! NSRegularExpression(pattern: $0) } // swiftlint:disable:this force_try

    // swiftlint:disable:next force_try
    private static let exprIDRegex = try! NSRegularExpression(pattern: "\\b(e@\\d+:\\d+)(?:#\\d+)?")

    static func normalize(_ output: String) -> String {
        ordinalRegexes.reduce(rewriteExpressionIDs(in: output)) {
            rewriteOrdinalMatches(in: $0, regex: $1)
        }
    }

    private static func rewriteExpressionIDs(in text: String) -> String {
        var remappedIDs: [String: [String: Int]] = [:]
        return GoldenHarnessMatchRewriter.rewrite(text, regex: exprIDRegex) { source, match in
            let baseRange = match.range(at: 1)
            let base = source.substring(with: baseRange)
            let full = source.substring(with: match.range)
            let id = remappedIDs[base]?[full] ?? (remappedIDs[base]?.count ?? 0)
            remappedIDs[base, default: [:]][full] = id
            return id == 0 ? base : "\(base)#\(id)"
        }
    }

    private static func rewriteOrdinalMatches(
        in text: String,
        regex: NSRegularExpression
    ) -> String {
        var remappedIDs: [Int: Int] = [:]
        return GoldenHarnessMatchRewriter.rewrite(text, regex: regex) { source, match in
            let prefixRange = match.range(at: 1)
            let valuesRange = match.range(at: 2)
            let rawValues = source.substring(with: valuesRange).split(separator: "_")
            let newValues = rawValues.compactMap { rawValue -> String? in
                guard let oldID = Int(rawValue) else { return nil }
                let id = remappedIDs[oldID, default: remappedIDs.count]
                remappedIDs[oldID] = id
                return String(id)
            }
            // Even an unreplaced multi-ID match contributes its valid IDs to
            // first-occurrence numbering, as the previous two-pass scan did.
            guard newValues.count == rawValues.count else { return nil }
            return "\(source.substring(with: prefixRange))\(newValues.joined(separator: "_"))"
        }
    }
}

/// Visit original UTF-16 match ranges in source order and append untouched
/// spans once. A nil replacement leaves that match unchanged.
enum GoldenHarnessMatchRewriter {
    static func rewrite(
        _ text: String,
        regex: NSRegularExpression,
        replacement: (NSString, NSTextCheckingResult) -> String?
    ) -> String {
        let source = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: source.length))
        guard !matches.isEmpty else { return text }

        let output = NSMutableString(capacity: source.length)
        var cursor = 0
        for match in matches {
            guard let value = replacement(source, match) else { continue }
            output.append(source.substring(with: NSRange(location: cursor, length: match.range.location - cursor)))
            output.append(value)
            cursor = NSMaxRange(match.range)
        }
        output.append(source.substring(from: cursor))
        return output as String
    }
}
