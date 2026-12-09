import Foundation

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
