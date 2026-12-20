import Foundation

// MARK: - StdlibArtifactSupport

extension LeanParser {
    private typealias CASEntryHeaderScan = @convention(c) (UnsafePointer<UInt8>?, Int) -> Int
    private typealias CASDigestMatch = @convention(c) (UnsafePointer<UInt8>?, Int, UnsafePointer<UInt8>?, Int) -> Int32
    private typealias CASEncodeHeader = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<Int>
    ) -> UnsafeMutablePointer<UInt8>?

    private static let casScanHeader = featureSymbol("kswiftk_lean_cas_scan_header", as: CASEntryHeaderScan.self)
    private static let casDigestMatches = featureSymbol("kswiftk_lean_cas_digest_matches", as: CASDigestMatch.self)
    private static let casEncodeHeader = featureSymbol("kswiftk_lean_cas_encode_header", as: CASEncodeHeader.self)

    static func contentAddressedPayload(_ entry: Data) -> Data? {
        guard let scan = casScanHeader, let matches = casDigestMatches else {
            preconditionFailure("Lean content-addressed header validation is unavailable")
        }
        return entry.withUnsafeBytes { rawEntry in
            let entryBytes = rawEntry.bindMemory(to: UInt8.self)
            let offset = scan(entryBytes.baseAddress, entryBytes.count)
            precondition((0 ... entryBytes.count).contains(offset), "Invalid Lean content-addressed payload offset")
            guard offset > 0 else { return nil }

            let payload = Data(entry.dropFirst(offset))
            let digest = Array(FileFingerprint.sha256Hex(payload).utf8)
            let result = digest.withUnsafeBufferPointer {
                matches(entryBytes.baseAddress, offset, $0.baseAddress, $0.count)
            }
            precondition(result == 0 || result == 1, "Invalid Lean content-addressed digest result")
            return result == 1 ? payload : nil
        }
    }

    static func contentAddressedHeader(for payload: Data) -> Data? {
        guard let encode = casEncodeHeader else {
            preconditionFailure("Lean content-addressed header encoding is unavailable")
        }
        let digest = Array(FileFingerprint.sha256Hex(payload).utf8)
        var count = 0
        guard let header = digest.withUnsafeBufferPointer({ encode($0.baseAddress, $0.count, &count) }) else {
            return nil
        }
        return Data(bytesNoCopy: header, count: count, deallocator: .free)
    }
}

extension LeanParser {
    private typealias EmitKeyMaterial = @convention(c) (
        UnsafeMutableRawPointer, UnsafePointer<UInt8>, Int
    ) -> Void

    private typealias EncodeKeyMaterial = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafePointer<Int>?, Int, UnsafeMutableRawPointer, EmitKeyMaterial
    ) -> Int32

    private static let encodeKeyMaterial = featureSymbol(
        "kswiftk_lean_parser_content_addressed_key_material", as: EncodeKeyMaterial.self
    )

    static func contentAddressedKeyMaterial(_ parts: [String]) -> Data {
        let encode = requireLeanResult(encodeKeyMaterial)
        var input: [UInt8] = []
        var offsets = [0]
        offsets.reserveCapacity(parts.count + 1)
        for var part in parts {
            part.withUTF8 { input.append(contentsOf: $0) }
            offsets.append(input.count)
        }

        var material = Data()
        let success = withUnsafeMutablePointer(to: &material) { output in
            input.withUnsafeBufferPointer { bytes in
                offsets.withUnsafeBufferPointer { boundaries in
                    encode(bytes.baseAddress, bytes.count, boundaries.baseAddress, boundaries.count, output) {
                        context, contents, count in
                        context.assumingMemoryBound(to: Data.self).pointee = Data(bytes: contents, count: count)
                    }
                }
            }
        }
        precondition(success == 1, "Lean could not encode content-addressed key material")
        return material
    }
}

extension LeanParser {
    struct LibraryManifestSchema {
        struct Issue {
            enum Kind: UInt64 {
                case missingFormatVersion = 1
                case unsupportedFormatVersion
                case missingModuleName
                case emptyModuleName
                case missingLanguageVersion
                case unsupportedLanguageVersion
                case missingLibraryTarget
                case missingStdlibTarget
                case targetMismatch
                case wrongStdlibKind
                case unknownStdlibProfile
                case missingStdlibHash
                case stdlibHashMismatch
                case emptyCompilerVersion
            }

            let kind: Kind
            let severity: DiagnosticSeverity
        }

        let isValid: Bool
        let stdlibProfile: StdlibProfile
        let issues: [Issue]
        let expectedHash: String?
    }

    private enum ManifestSchemaStatus: UInt64 {
        case needsHash
        case rejected
        case accepted
    }

    private static let manifestSchemaEntry = featureSymbol(
        "kswiftk_lean_parser_library_manifest_schema", as: WordPlan.self
    )

    static func libraryManifestSchema(
        _ manifest: LibraryManifest,
        currentTarget: String,
        isStdlibArtifact: Bool,
        bundledHash: (StdlibProfile) -> String
    ) -> LibraryManifestSchema? {
        guard let entry = manifestSchemaEntry else { return nil }

        func presence(_ value: String?) -> UInt64 {
            guard let value else { return 0 }
            return value.isEmpty ? 1 : 2
        }

        func append(_ text: String?, to input: inout [UInt64]) {
            guard let text else {
                input.append(UInt64.max)
                return
            }
            // Lean compares UTF-8 bytes. Swift String equality recognizes canonical equivalents.
            let utf8 = text.precomposedStringWithCanonicalMapping.utf8
            input.append(UInt64(utf8.count))
            input.append(contentsOf: utf8.lazy.map(UInt64.init))
        }

        var input: [UInt64] = [
            isStdlibArtifact ? 1 : 0,
            manifest.formatVersion == nil ? 0 : 1,
            UInt64(bitPattern: Int64(manifest.formatVersion ?? 0)),
            presence(manifest.moduleName),
            presence(manifest.compilerVersion),
        ]
        for text in [
            manifest.kotlinLanguageVersion, manifest.target, manifest.libraryKind,
            manifest.stdlibProfile, manifest.stdlibManifestHash, currentTarget,
        ] {
            append(text, to: &input)
        }
        append(nil, to: &input)

        // Status, profile, and at most eight diagnostics (one per validated field).
        var output = [UInt64](repeating: 0, count: 10)
        func run() -> (status: ManifestSchemaStatus, profile: StdlibProfile, written: Int)? {
            let written = input.withUnsafeBufferPointer { inputBuffer in
                output.withUnsafeMutableBufferPointer { outputBuffer in
                    entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
                }
            }
            guard written >= 2, written <= UInt64(output.count),
                  let status = ManifestSchemaStatus(rawValue: output[0])
            else { return nil }
            let profile: StdlibProfile
            switch output[1] {
            case 0: profile = .full
            case 1: profile = .minimal
            default: return nil
            }
            return (status, profile, Int(written))
        }

        guard var result = run() else { return nil }
        let expectedHash: String?
        if result.status == .needsHash {
            guard result.written == 2 else { return nil }
            let hash = bundledHash(result.profile)
            expectedHash = hash
            input.removeLast()
            append(hash, to: &input)
            guard let completed = run(), completed.status != .needsHash else { return nil }
            result = completed
        } else {
            expectedHash = nil
        }

        var issues: [LibraryManifestSchema.Issue] = []
        for word in output[2..<result.written] {
            guard let kind = LibraryManifestSchema.Issue.Kind(rawValue: word / 2) else { return nil }
            issues.append(.init(kind: kind, severity: word % 2 == 1 ? .error : .warning))
        }
        return LibraryManifestSchema(
            isValid: result.status == .accepted,
            stdlibProfile: result.profile,
            issues: issues,
            expectedHash: expectedHash
        )
    }
}

extension LeanParser {
    private typealias ManifestMergePlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    private static let manifestMergeEntry = featureSymbol("kswiftk_lean_parser_manifest_merge", as: ManifestMergePlan.self)

    /// Runs the Lean manifest merge. Input per the FFI layout; returns the
    /// merged tree words (pre-order encoding) or nil when unavailable.
    static func manifestMerge(_ input: [UInt64]) -> [UInt64]? {
        guard let call = manifestMergeEntry, input.count >= 8 else { return nil }
        var output = Array(repeating: UInt64.max, count: input.count * 2 + 64)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                call(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count >= 4, count <= output.count, count != UInt64.max else { return nil }
        return Array(output[0 ..< Int(count)])
    }
}

extension LeanParser {
    private static let manifestResolutionEntry = featureSymbol(
        "kswiftk_lean_parser_manifest_resolution", as: WordPlan.self
    )

    static func resolveManifestAttributes(
        _ attributes: [(element: String, name: String, value: String)],
        package: String,
        applicationID: String
    ) -> [String]? {
        guard !attributes.isEmpty else { return [] }
        let originalValues = attributes.map(\.value)
        guard let values = substituteManifestApplicationID(originalValues, applicationID: applicationID) else {
            return nil
        }

        var input: [UInt64] = [1, UInt64(attributes.count)]
        appendManifestResolutionString(package, to: &input)
        var capacity = attributes.count * (package.utf8.count + 2)
        for (attribute, value) in zip(attributes, values) {
            appendManifestResolutionString(attribute.element, to: &input)
            appendManifestResolutionString(attribute.name, to: &input)
            appendManifestResolutionString(value, to: &input)
            // Swift's prefix and character searches use Unicode grapheme boundaries.
            input.append(value.hasPrefix(".") ? 1 : 0)
            input.append(value.contains(".") ? 1 : 0)
            capacity += value.utf8.count
        }
        return runManifestResolution(input, count: attributes.count, capacity: capacity)
    }

    private static func substituteManifestApplicationID(
        _ values: [String], applicationID: String
    ) -> [String]? {
        // Use Foundation's NSString matching, including matches within a Swift Character.
        let pieces = values.map { ($0 as NSString).components(separatedBy: "${applicationId}") }
        guard pieces.contains(where: { $0.count > 1 }) else { return values }

        var input: [UInt64] = [0, UInt64(pieces.count)]
        appendManifestResolutionString(applicationID, to: &input)
        var capacity = values.count
        for row in pieces {
            input.append(UInt64(row.count))
            capacity += (row.count - 1) * applicationID.utf8.count
            for piece in row {
                appendManifestResolutionString(piece, to: &input)
                capacity += piece.utf8.count
            }
        }
        return runManifestResolution(input, count: values.count, capacity: capacity)
    }

    private static func appendManifestResolutionString(_ value: String, to words: inout [UInt64]) {
        words.append(UInt64(value.utf8.count))
        words.append(contentsOf: value.utf8.lazy.map(UInt64.init))
    }

    private static func runManifestResolution(
        _ input: [UInt64], count: Int, capacity: Int
    ) -> [String]? {
        guard let entry = manifestResolutionEntry else { return nil }
        var output = [UInt64](repeating: 0, count: capacity)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard written <= UInt64(output.count) else { return nil }
        var index = 0
        var values: [String] = []
        values.reserveCapacity(count)
        for _ in 0..<count {
            guard index < Int(written) else { return nil }
            let length = output[index]
            index += 1
            guard length <= written - UInt64(index) else { return nil }
            let end = index + Int(length)
            let words = output[index..<end]
            guard words.allSatisfy({ $0 <= UInt8.max }),
                  let value = String(bytes: words.lazy.map(UInt8.init), encoding: .utf8)
            else { return nil }
            values.append(value)
            index = end
        }
        return index == Int(written) ? values : nil
    }
}

extension LeanParser {
    static func manifestWrap(_ input: [UInt64]) -> [UInt64]? {
        guard input.count >= 2 else { return nil }
        let count = Int(input[0])
        guard input.count >= 2 + count else { return nil }
        let bytes = Array(input[1 ... count])
        let hasMain = input[1 + count]
        guard let result = runScan(
            ManifestWrapInput(bytes: bytes, hasMain: hasMain),
            capacityBoost: 2 * bytes.count + 64
        ) else { return nil }
        return result.manifest
    }
}

/// Public facade for CompilerBackend: `LeanParser` is internal to CompilerCore.
public enum LeanManifestWrap {
    public static func wrap(_ input: [UInt64]) -> [UInt64]? {
        LeanParser.manifestWrap(input)
    }
}

extension LeanParser {
    private static let stdlibArtifactCompatibilityEntry = featureSymbol(
        "kswiftk_lean_parser_stdlib_artifact_compatibility",
        as: WordPlan.self
    )

    static func stdlibArtifactCompatibility(
        formatVersion: Int?,
        moduleName: String?,
        libraryKind: String?,
        kotlinLanguageVersion: String?,
        expectedKotlinLanguageVersion: String,
        compilerVersion: String?,
        expectedCompilerVersion: String,
        target: String?,
        expectedTarget: String,
        profile: String?,
        requestedProfile: String,
        stdlibManifestHash: String?,
        expectedManifestHash: String
    ) -> LeanStdlibArtifactCompatibility.Outcome {
        guard let call = stdlibArtifactCompatibilityEntry else {
            preconditionFailure("Lean stdlib artifact compatibility evaluation is unavailable")
        }
        var input: [UInt64] = []
        if let formatVersion {
            input.append(1)
            input.append(UInt64(bitPattern: Int64(formatVersion)))
        } else {
            input.append(0)
            input.append(0)
        }
        appendManifestString(moduleName, to: &input)
        appendManifestString(libraryKind, to: &input)
        appendManifestString(kotlinLanguageVersion, to: &input)
        appendManifestString(expectedKotlinLanguageVersion, to: &input)
        appendManifestString(compilerVersion, to: &input)
        appendManifestString(expectedCompilerVersion, to: &input)
        appendManifestString(target, to: &input)
        appendManifestString(expectedTarget, to: &input)
        appendManifestString(profile, to: &input)
        appendManifestString(requestedProfile, to: &input)
        appendManifestString(stdlibManifestHash, to: &input)
        appendManifestString(expectedManifestHash, to: &input)
        var output = [UInt64](repeating: UInt64.max, count: 3)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                call(inputBuffer.baseAddress!, input.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard written == 3 else {
            preconditionFailure("Lean stdlib artifact compatibility evaluation did not return a valid result")
        }
        switch output[0] {
        case 0, 1:
            guard let version = Int(exactly: output[1]), version == 1 || version == 2 else {
                preconditionFailure("Lean stdlib artifact compatibility evaluation returned an invalid version")
            }
            return LeanStdlibArtifactCompatibility.Outcome(formatVersion: version, reason: nil)
        case 2:
            return LeanStdlibArtifactCompatibility.Outcome(
                formatVersion: nil,
                reason: "manifest formatVersion must be 1 or 2"
            )
        case 3:
            return LeanStdlibArtifactCompatibility.Outcome(
                formatVersion: nil,
                reason: "manifest moduleName must be KSwiftKStdlib"
            )
        case 4:
            return LeanStdlibArtifactCompatibility.Outcome(formatVersion: nil, reason: "manifest libraryKind must be stdlib")
        case 5:
            return LeanStdlibArtifactCompatibility.Outcome(
                formatVersion: nil,
                reason: "manifest kotlinLanguageVersion is incompatible"
            )
        case 6:
            return LeanStdlibArtifactCompatibility.Outcome(formatVersion: nil, reason: "manifest compilerVersion is incompatible")
        case 7:
            return LeanStdlibArtifactCompatibility.Outcome(
                formatVersion: nil,
                reason: "manifest target does not match \(expectedTarget)"
            )
        case 8:
            let declaredProfile = output[2] == 1 ? "minimal" : "full"
            return LeanStdlibArtifactCompatibility.Outcome(
                formatVersion: nil,
                reason: "manifest stdlibProfile '\(declaredProfile)' does not match requested '\(requestedProfile)'"
            )
        case 9:
            return LeanStdlibArtifactCompatibility.Outcome(
                formatVersion: nil,
                reason: "manifest stdlibManifestHash does not match bundled sources"
            )
        default:
            preconditionFailure("Lean stdlib artifact compatibility evaluation returned an invalid decision")
        }
    }

    private static func appendManifestString(_ string: String?, to input: inout [UInt64]) {
        guard let string else {
            input.append(0)
            input.append(0)
            return
        }
        let units = string.utf16.map(UInt64.init)
        input.append(1)
        input.append(UInt64(units.count))
        input.append(contentsOf: units)
    }
}

public enum LeanStdlibArtifactCompatibility {
    public struct Outcome: Sendable {
        public let formatVersion: Int?
        public let reason: String?

        fileprivate init(formatVersion: Int?, reason: String?) {
            self.formatVersion = formatVersion
            self.reason = reason
        }
    }

    public static func evaluate(
        formatVersion: Int?,
        moduleName: String?,
        libraryKind: String?,
        kotlinLanguageVersion: String?,
        expectedKotlinLanguageVersion: String,
        compilerVersion: String?,
        expectedCompilerVersion: String,
        target: String?,
        expectedTarget: String,
        profile: String?,
        requestedProfile: String,
        stdlibManifestHash: String?,
        expectedManifestHash: String
    ) -> Outcome {
        LeanParser.stdlibArtifactCompatibility(
            formatVersion: formatVersion,
            moduleName: moduleName,
            libraryKind: libraryKind,
            kotlinLanguageVersion: kotlinLanguageVersion,
            expectedKotlinLanguageVersion: expectedKotlinLanguageVersion,
            compilerVersion: compilerVersion,
            expectedCompilerVersion: expectedCompilerVersion,
            target: target,
            expectedTarget: expectedTarget,
            profile: profile,
            requestedProfile: requestedProfile,
            stdlibManifestHash: stdlibManifestHash,
            expectedManifestHash: expectedManifestHash
        )
    }
}

package enum LeanStdlibExplicitArtifactStatus {
    case absent
    case pending
    case valid
    case invalid
}

package enum LeanStdlibPackagedArtifactStatus {
    case missing
    case invalid
    case valid
}

package enum LeanStdlibCacheDirectoryStatus {
    case pending
    case available
    case unavailable
}

package enum LeanStdlibArtifactResolutionAction: Equatable {
    case invalidInput
    case inspectExplicit
    case useExplicit
    case rejectExplicit
    case loadPackagedCandidates
    case inspectPackaged(Int)
    case usePackaged(Int)
    case resolveCacheDirectory
    case buildFromCache
    case cacheUnavailable
}

package enum LeanStdlibArtifactResolutionPlanner {
    package static func candidateRelativePaths(profile: StdlibProfile) -> [String] {
        let profileCode: UInt64 = profile == .full ? 0 : 1
        return requireLeanResult(LeanParser.stdlibArtifactCandidatePaths(profileCode: profileCode))
    }

    package static func nextAction(
        explicitStatus: LeanStdlibExplicitArtifactStatus,
        candidateCount: Int?,
        packageStatuses: [LeanStdlibPackagedArtifactStatus],
        cacheStatus: LeanStdlibCacheDirectoryStatus
    ) -> LeanStdlibArtifactResolutionAction {
        let result = requireLeanResult(LeanParser.stdlibArtifactResolutionAction(
            explicitStatus: statusCode(explicitStatus),
            candidateCount: candidateCount,
            packageStatuses: packageStatuses.map(statusCode),
            cacheStatus: statusCode(cacheStatus)
        ))
        guard result.count == 2,
              result[0] <= 9,
              result[1] <= UInt64(Int.max)
        else { return .invalidInput }
        let index = Int(result[1])
        switch result[0] {
        case 0: return .invalidInput
        case 1: return .inspectExplicit
        case 2: return .useExplicit
        case 3: return .rejectExplicit
        case 4: return .loadPackagedCandidates
        case 5: return .inspectPackaged(index)
        case 6: return .usePackaged(index)
        case 7: return .resolveCacheDirectory
        case 8: return .buildFromCache
        case 9: return .cacheUnavailable
        default: return .invalidInput
        }
    }

    private static func statusCode(_ status: LeanStdlibExplicitArtifactStatus) -> UInt64 {
        switch status {
        case .absent: 0
        case .pending: 1
        case .valid: 2
        case .invalid: 3
        }
    }

    private static func statusCode(_ status: LeanStdlibPackagedArtifactStatus) -> UInt64 {
        switch status {
        case .missing: 0
        case .invalid: 1
        case .valid: 2
        }
    }

    private static func statusCode(_ status: LeanStdlibCacheDirectoryStatus) -> UInt64 {
        switch status {
        case .pending: 0
        case .available: 1
        case .unavailable: 2
        }
    }
}

extension LeanParser {
    private static let stdlibArtifactCandidatePathsEntry = featureSymbol(
        "kswiftk_lean_parser_stdlib_artifact_candidate_paths", as: WordPlan.self
    )
    private static let stdlibArtifactResolutionEntry = featureSymbol(
        "kswiftk_lean_parser_stdlib_artifact_resolution", as: WordPlan.self
    )

    static func stdlibArtifactCandidatePaths(profileCode: UInt64) -> [String]? {
        guard profileCode <= 1, let entry = stdlibArtifactCandidatePathsEntry else { return nil }
        let input: [UInt64] = [profileCode]
        var output = [UInt64](repeating: 0, count: 512)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard written != UInt64.max,
              written >= 1,
              written <= UInt64(output.count),
              output[0] == 6
        else { return nil }

        let count = Int(written)
        var offset = 1
        var paths: [String] = []
        paths.reserveCapacity(6)
        for _ in 0 ..< 6 {
            guard offset < count, output[offset] <= UInt64(Int.max) else { return nil }
            let byteCount = Int(output[offset])
            offset += 1
            guard byteCount <= count - offset else { return nil }
            var bytes: [UInt8] = []
            bytes.reserveCapacity(byteCount)
            for index in offset ..< offset + byteCount {
                guard output[index] <= 255 else { return nil }
                bytes.append(UInt8(output[index]))
            }
            offset += byteCount
            paths.append(String(decoding: bytes, as: UTF8.self))
        }
        guard offset == count else { return nil }
        return paths
    }

    static func stdlibArtifactResolutionAction(
        explicitStatus: UInt64,
        candidateCount: Int?,
        packageStatuses: [UInt64],
        cacheStatus: UInt64
    ) -> [UInt64]? {
        guard explicitStatus <= 3,
              cacheStatus <= 2,
              packageStatuses.count <= 6,
              packageStatuses.allSatisfy({ $0 <= 2 }),
              candidateCount.map({ 0 ... 6 ~= $0 && packageStatuses.count <= $0 }) ?? packageStatuses.isEmpty
        else { return nil }
        let countWord = candidateCount.map(UInt64.init) ?? UInt64.max
        let input: [UInt64] = [
            explicitStatus,
            cacheStatus,
            countWord,
            UInt64(packageStatuses.count),
        ] + packageStatuses
        guard let entry = stdlibArtifactResolutionEntry else { return nil }
        var output = [UInt64](repeating: UInt64.max, count: 2)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard written == 2, output[0] <= 9 else { return nil }
        return output
    }
}

extension LeanParser {
    static func stdlibPackageInclusions(
        profile: UInt8,
        exactExcluded: [String],
        prefixExcluded: [String],
        packages: [String]
    ) -> [Bool]? {
        var input = stdlibPackageConfiguration(
            profile: profile, exactExcluded: exactExcluded, prefixExcluded: prefixExcluded
        )
        input.append(0)
        input.append(UInt64(packages.count))
        for package in packages {
            appendStdlibPackageString(package, to: &input)
        }
        let capacity = packages.count + 1
        guard let output = runStdlibPackageInclusion(input, capacity: capacity),
              output.count == capacity, output.first == UInt64(packages.count)
        else { return nil }
        return output.dropFirst().map { $0 != 0 }
    }

    static func stdlibSourcePackage(
        profile: UInt8,
        exactExcluded: [String],
        prefixExcluded: [String],
        contents: Data
    ) -> (package: String, includes: Bool)? {
        var input = stdlibPackageConfiguration(
            profile: profile, exactExcluded: exactExcluded, prefixExcluded: prefixExcluded
        )
        input.append(1)
        let sourceStart = input.count
        let text = String(data: contents, encoding: .utf8) ?? ""
        input.append(contentsOf: text.utf8.map(UInt64.init))
        if text.utf8.contains(where: { $0 >= 0x80 }) {
            // Preserve Character boundaries for ASCII markers followed by a combining scalar.
            var offset = sourceStart
            for character in text {
                let byteCount = character.utf8.count
                if byteCount > 1, (0x20 ..< 0x7F).contains(input[offset]) {
                    input[offset] |= 0x100
                }
                offset += byteCount
            }
        }
        let capacity = input.count - sourceStart + 1
        guard let output = runStdlibPackageInclusion(input, capacity: capacity),
              let included = output.first, included <= 1,
              output.dropFirst().allSatisfy({ $0 <= 0xFF })
        else { return nil }
        let bytes = output.dropFirst().map(UInt8.init)
        let package = String(decoding: bytes, as: UTF8.self)
        guard package.utf8.elementsEqual(bytes) else { return nil }
        return (package, included == 1)
    }

    private static func appendStdlibPackageString(_ string: String, to input: inout [UInt64]) {
        input.append(UInt64(string.utf8.count))
        input.append(contentsOf: string.utf8.map(UInt64.init))
    }

    private static func stdlibPackageConfiguration(
        profile: UInt8,
        exactExcluded: [String],
        prefixExcluded: [String]
    ) -> [UInt64] {
        var input: [UInt64] = [UInt64(profile), UInt64(exactExcluded.count)]
        for package in exactExcluded { appendStdlibPackageString(package, to: &input) }
        input.append(UInt64(prefixExcluded.count))
        for prefix in prefixExcluded { appendStdlibPackageString(prefix, to: &input) }
        return input
    }

    private static func runStdlibPackageInclusion(_ input: [UInt64], capacity: Int) -> ArraySlice<UInt64>? {
        guard let result = runScan(
            StdlibPackageInclusionInput(words: input),
            capacityBoost: capacity + 4
        ), result.valid != 0, result.output.count <= capacity else { return nil }
        return result.output[...]
    }
}

struct StdlibTemplatePlanLine {
    let role: Int
    let conditionMask: UInt64
    let keepsListed: Bool
}

extension LeanParser {
    static func stdlibTemplateScan(_ input: [UInt64]) -> (errorLine: Int, reason: Int, lines: [StdlibTemplatePlanLine])?? {
        guard input.count >= 1 else { return nil }
        let lineCount = Int(input[0])
        guard let result = runScan(StdlibTemplateInput(words: Array(input.dropFirst()))) else { return nil }
        guard result.line <= UInt64(Int.max), result.reason <= UInt64(Int.max) else { return nil }
        if result.status == 0 {
            return .some((errorLine: Int(result.line), reason: Int(result.reason), lines: []))
        }
        let triples = result.triples
        guard triples.count == 3 * lineCount else { return nil }
        var lines: [StdlibTemplatePlanLine] = []
        for i in 0 ..< lineCount {
            guard triples[3 * i] <= UInt64(Int.max) else { return nil }
            lines.append(StdlibTemplatePlanLine(
                role: Int(triples[3 * i]),
                conditionMask: triples[3 * i + 1],
                keepsListed: triples[3 * i + 2] == 1
            ))
        }
        return .some((errorLine: -1, reason: 0, lines: lines))
    }
}

// MARK: - BundledPredeclare

enum LeanBundledPredeclareRowKind: UInt8 {
    case classOnly = 0
    case interfaceOnly = 1
    case classOrInterface = 2
    case any = 3
}

enum LeanBundledPredeclareDeclKind: UInt8 {
    case `class` = 0
    case interface = 1
    case object = 2
    case typeAlias = 3
}

enum LeanBundledPredeclareOwnerKind: UInt64 {
    case none = 0
    case skipFile = 1
    case basenameNominal = 2
}

struct LeanBundledPredeclareBasenameNominal: Equatable {
    let basename: String
    let nominal: String
}

struct LeanBundledPredeclareRowInput: Equatable {
    let packageFQName: [String]
    let kind: LeanBundledPredeclareRowKind
    let names: [String]
    let paths: [String]
    let basenameNominals: [LeanBundledPredeclareBasenameNominal]
    let bundledStdlibOnly: Bool
    let skipFileIfDefined: [String]
    let skipSweepIfDefined: [String]
    let shells: [String]
    let firstShellTypeParameter: String?
}

struct LeanBundledPredeclareDeclInput: Equatable {
    let kind: LeanBundledPredeclareDeclKind
    let name: String
}

struct LeanBundledPredeclareFileInput: Equatable {
    let packageFQName: [String]
    let path: String
    let isBundledStdlib: Bool
    let hasFileScope: Bool
    let decls: [LeanBundledPredeclareDeclInput]
}

struct LeanBundledPredeclareFileAction: Equatable {
    let fileIndex: Int
    let ownerKind: LeanBundledPredeclareOwnerKind
    let basenameNominalIndex: Int?
}

struct LeanBundledPredeclareBasenameNominalInternAction: Equatable {
    let fileIndex: Int
    let basenameNominalIndex: Int
}

struct LeanBundledPredeclareShellAction: Equatable {
    let shellIndex: Int
    let hasTypeParameter: Bool
}

struct LeanBundledPredeclareRowPlan: Equatable {
    let hasSkipSweepQuery: Bool
    let basenameNominalInternActions: [LeanBundledPredeclareBasenameNominalInternAction]
    let fileActions: [LeanBundledPredeclareFileAction]
    let shellActions: [LeanBundledPredeclareShellAction]
}

struct LeanBundledPredeclarePlan: Equatable {
    let rows: [LeanBundledPredeclareRowPlan]
}

extension LeanParser {
    private static func appendBundledPredeclareU32(_ bytes: inout [UInt8], _ value: Int) {
        precondition(value >= 0 && value <= UInt32.max)
        let value = UInt32(value)
        bytes.append(UInt8(value & 0xff))
        bytes.append(UInt8((value >> 8) & 0xff))
        bytes.append(UInt8((value >> 16) & 0xff))
        bytes.append(UInt8((value >> 24) & 0xff))
    }

    private static func appendBundledPredeclareText(_ bytes: inout [UInt8], _ text: String) {
        let utf8 = Array(text.utf8)
        appendBundledPredeclareU32(&bytes, utf8.count)
        bytes.append(contentsOf: utf8)
    }

    private static func appendBundledPredeclareTextList(_ bytes: inout [UInt8], _ texts: [String]) {
        appendBundledPredeclareU32(&bytes, texts.count)
        for text in texts {
            appendBundledPredeclareText(&bytes, text)
        }
    }

    private static func encodeBundledPredeclareInput(
        rows: [LeanBundledPredeclareRowInput],
        files: [LeanBundledPredeclareFileInput]
    ) -> [UInt8] {
        // Version 1 layout: row records in table order, then file records in sorted-file order.
        // Counts and string lengths are little-endian UInt32; strings are UTF-8 bytes.
        var bytes: [UInt8] = []
        appendBundledPredeclareU32(&bytes, 1)
        appendBundledPredeclareU32(&bytes, rows.count)
        for row in rows {
            appendBundledPredeclareTextList(&bytes, row.packageFQName)
            bytes.append(row.kind.rawValue)
            appendBundledPredeclareTextList(&bytes, row.names)
            appendBundledPredeclareTextList(&bytes, row.paths)
            appendBundledPredeclareU32(&bytes, row.basenameNominals.count)
            for entry in row.basenameNominals {
                appendBundledPredeclareText(&bytes, entry.basename)
                appendBundledPredeclareText(&bytes, entry.nominal)
            }
            bytes.append(row.bundledStdlibOnly ? 1 : 0)
            appendBundledPredeclareTextList(&bytes, row.skipFileIfDefined)
            appendBundledPredeclareTextList(&bytes, row.skipSweepIfDefined)
            appendBundledPredeclareTextList(&bytes, row.shells)
            if let firstShellTypeParameter = row.firstShellTypeParameter {
                bytes.append(1)
                appendBundledPredeclareText(&bytes, firstShellTypeParameter)
            } else {
                bytes.append(0)
            }
        }
        appendBundledPredeclareU32(&bytes, files.count)
        for file in files {
            appendBundledPredeclareTextList(&bytes, file.packageFQName)
            appendBundledPredeclareText(&bytes, file.path)
            bytes.append(file.isBundledStdlib ? 1 : 0)
            bytes.append(file.hasFileScope ? 1 : 0)
            appendBundledPredeclareU32(&bytes, file.decls.count)
            for decl in file.decls {
                bytes.append(decl.kind.rawValue)
                appendBundledPredeclareText(&bytes, decl.name)
            }
        }
        return bytes
    }

    private static func bundledPredeclareOutputWordLimit(
        rows: [LeanBundledPredeclareRowInput],
        files: [LeanBundledPredeclareFileInput]
    ) -> Int {
        2 + rows.reduce(0) { partial, row in
            partial + 4 + files.count * 5 + row.shells.count * 2
        }
    }

    private static func bundledPredeclareInt(_ word: UInt64) -> Int? {
        word <= UInt64(Int.max) ? Int(word) : nil
    }

    private static func decodeBundledPredeclarePlan(
        words: [UInt64],
        rows: [LeanBundledPredeclareRowInput],
        files: [LeanBundledPredeclareFileInput]
    ) -> LeanBundledPredeclarePlan? {
        guard words.count >= 2, words[0] == 1, words[1] == UInt64(rows.count) else { return nil }
        var cursor = 2
        var rowPlans: [LeanBundledPredeclareRowPlan] = []
        rowPlans.reserveCapacity(rows.count)
        for row in rows {
            guard cursor + 4 <= words.count else { return nil }
            let hasSkipSweepQuery = words[cursor]
            guard let fileActionCount = bundledPredeclareInt(words[cursor + 1]),
                  let shellActionCount = bundledPredeclareInt(words[cursor + 2]),
                  let basenameInternActionCount = bundledPredeclareInt(words[cursor + 3]),
                  hasSkipSweepQuery <= 1,
                  (hasSkipSweepQuery == 1) == !row.skipSweepIfDefined.isEmpty
            else { return nil }
            cursor += 4

            var basenameNominalInternActions: [LeanBundledPredeclareBasenameNominalInternAction] = []
            basenameNominalInternActions.reserveCapacity(basenameInternActionCount)
            var previousInternFileIndex = -1
            for _ in 0 ..< basenameInternActionCount {
                guard cursor + 2 <= words.count,
                      let fileIndex = bundledPredeclareInt(words[cursor]),
                      let basenameIndexPlusOne = bundledPredeclareInt(words[cursor + 1]),
                      fileIndex >= 0, fileIndex < files.count, fileIndex > previousInternFileIndex,
                      basenameIndexPlusOne > 0, basenameIndexPlusOne <= row.basenameNominals.count
                else { return nil }
                cursor += 2
                previousInternFileIndex = fileIndex
                basenameNominalInternActions.append(LeanBundledPredeclareBasenameNominalInternAction(
                    fileIndex: fileIndex,
                    basenameNominalIndex: basenameIndexPlusOne - 1
                ))
            }

            var fileActions: [LeanBundledPredeclareFileAction] = []
            fileActions.reserveCapacity(fileActionCount)
            var previousFileIndex = -1
            for _ in 0 ..< fileActionCount {
                guard cursor + 3 <= words.count,
                      let fileIndex = bundledPredeclareInt(words[cursor]),
                      let ownerKind = LeanBundledPredeclareOwnerKind(rawValue: words[cursor + 1]),
                      let basenameIndexPlusOne = bundledPredeclareInt(words[cursor + 2]),
                      fileIndex >= 0, fileIndex < files.count, fileIndex > previousFileIndex
                else { return nil }
                cursor += 3
                previousFileIndex = fileIndex

                let basenameNominalIndex: Int?
                switch ownerKind {
                case .basenameNominal:
                    guard basenameIndexPlusOne > 0, basenameIndexPlusOne <= row.basenameNominals.count else { return nil }
                    basenameNominalIndex = basenameIndexPlusOne - 1
                case .none, .skipFile:
                    guard basenameIndexPlusOne == 0 else { return nil }
                    basenameNominalIndex = nil
                }
                fileActions.append(LeanBundledPredeclareFileAction(
                    fileIndex: fileIndex,
                    ownerKind: ownerKind,
                    basenameNominalIndex: basenameNominalIndex
                ))
            }

            guard shellActionCount == row.shells.count else { return nil }
            var shellActions: [LeanBundledPredeclareShellAction] = []
            shellActions.reserveCapacity(shellActionCount)
            for expectedShellIndex in 0 ..< shellActionCount {
                guard cursor + 2 <= words.count,
                      let shellIndex = bundledPredeclareInt(words[cursor]),
                      shellIndex == expectedShellIndex,
                      words[cursor + 1] <= 1
                else { return nil }
                let hasTypeParameter = words[cursor + 1] == 1
                let expectedTypeParameter = expectedShellIndex == 0 && row.firstShellTypeParameter != nil
                guard hasTypeParameter == expectedTypeParameter else { return nil }
                cursor += 2
                shellActions.append(LeanBundledPredeclareShellAction(
                    shellIndex: shellIndex,
                    hasTypeParameter: hasTypeParameter
                ))
            }
            rowPlans.append(LeanBundledPredeclareRowPlan(
                hasSkipSweepQuery: hasSkipSweepQuery == 1,
                basenameNominalInternActions: basenameNominalInternActions,
                fileActions: fileActions,
                shellActions: shellActions
            ))
        }
        guard cursor == words.count else { return nil }
        return LeanBundledPredeclarePlan(rows: rowPlans)
    }

    static func bundledPredeclarePlan(
        rows: [LeanBundledPredeclareRowInput],
        files: [LeanBundledPredeclareFileInput]
    ) -> LeanBundledPredeclarePlan? {
        let input = encodeBundledPredeclareInput(rows: rows, files: files)
        guard let result = runScan(
            BundledPredeclareInput(bytes: input),
            capacityBoost: bundledPredeclareOutputWordLimit(rows: rows, files: files)
        ) else { return nil }
        return decodeBundledPredeclarePlan(words: result.words, rows: rows, files: files)
    }
}
