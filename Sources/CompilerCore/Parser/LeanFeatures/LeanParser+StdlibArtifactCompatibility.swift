import Foundation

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
