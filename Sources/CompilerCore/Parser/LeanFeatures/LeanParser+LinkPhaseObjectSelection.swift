import Foundation

package enum LeanLinkPhaseObjectPathSource: Equatable {
    case none
    case prelinkedRuntime
    case manifestObjects
    case directoryObjects

    package var includesRuntime: Bool {
        self == .prelinkedRuntime
    }
}

package enum LeanLinkPhaseObjectPathPlanner {
    private static let entry = LeanParser.featureSymbol(
        "kswiftk_lean_parser_link_phase_object_selection", as: LeanParser.WordPlan.self
    )

    package static func select(
        manifestObjectsPresent: Bool,
        manifestFormatVersion: Int?,
        libraryKind: String?,
        stdlibManifestHash: String?,
        expectedStdlibManifestHash: String,
        compilerVersion: String?,
        expectedCompilerVersion: String,
        prelinkedCompilerVersion: String?,
        prelinkedFormatVersion: Int?,
        prelinkedObjectIncludesRuntime: Bool,
        prelinkedObjectIsUsable: Bool,
        prelinkedRuntimeFingerprint: String?,
        expectedRuntimeFingerprint: String?,
        prelinkedLinkPlanKey: String?,
        expectedLinkPlanKey: String?,
        manifestTarget: String?,
        expectedTarget: String?,
        manifestObjectCount: Int,
        directoryObjectCount: Int
    ) -> LeanLinkPhaseObjectPathSource {
        guard let entry else {
            preconditionFailure("Lean link-phase object selection is unavailable")
        }
        var input: [UInt64] = []
        input.append(manifestObjectsPresent ? 1 : 0)
        input.append(prelinkedObjectIncludesRuntime ? 1 : 0)
        input.append(prelinkedObjectIsUsable ? 1 : 0)
        appendManifestInteger(manifestFormatVersion, to: &input)
        appendManifestInteger(prelinkedFormatVersion, to: &input)
        appendManifestString(libraryKind, to: &input)
        appendManifestString(stdlibManifestHash, to: &input)
        appendManifestString(expectedStdlibManifestHash, to: &input)
        appendManifestString(compilerVersion, to: &input)
        appendManifestString(expectedCompilerVersion, to: &input)
        appendManifestString(prelinkedCompilerVersion, to: &input)
        appendManifestString(prelinkedRuntimeFingerprint, to: &input)
        appendManifestString(expectedRuntimeFingerprint, to: &input)
        appendManifestString(prelinkedLinkPlanKey, to: &input)
        appendManifestString(expectedLinkPlanKey, to: &input)
        appendManifestString(manifestTarget, to: &input)
        appendManifestString(expectedTarget, to: &input)
        input.append(UInt64(manifestObjectCount))
        input.append(UInt64(directoryObjectCount))

        var output: [UInt64] = [UInt64.max]
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard written == 1 else {
            preconditionFailure("Lean link-phase object selection returned no decision")
        }
        switch output[0] {
        case 0: return .none
        case 1: return .prelinkedRuntime
        case 2: return .manifestObjects
        case 3: return .directoryObjects
        default:
            preconditionFailure("Lean link-phase object selection returned an invalid decision")
        }
    }

    private static func appendManifestInteger(_ value: Int?, to input: inout [UInt64]) {
        guard let value else {
            input.append(0)
            input.append(0)
            return
        }
        input.append(1)
        input.append(value >= 0 ? UInt64(value) : UInt64.max)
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
