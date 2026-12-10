import Foundation

/// Typed bridge for the Lean-proved text callable-reference target selection
/// (`ParserProofs.TextReferenceSelection`). The planner encodes the query and
/// the operation table into the scan byte layout documented in
/// `ParserProofs/Runtime/TextReferenceSelection.lean`; the decision itself is
/// made entirely in Lean.
enum LeanTextReferenceTargetPlanner {
    enum Decision: Equatable {
        case none
        case charIteratorNext
        case facade
        case operation(Int)
    }

    struct LibraryFacts {
        /// 0 = no adaptation, 1 = `charIteratorNext`, 2 = any other adaptation.
        var adaptation: UInt64
        var hasExtensionReceiver: Bool
        var methodIsStatic: Bool
        var methodIsConstructor: Bool
        var methodIsSuspend: Bool
        var owner: String
        var name: String
        var anyVarargDeclarations: Bool
    }

    struct Query {
        var sourcePath: String?
        var receiverReferenceName: String?
        var receiverIsNullable: Bool
        var functionName: String
        var parameterDescriptors: [String]
    }

    private static func appendU64(_ bytes: inout [UInt8], _ value: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    private static func appendString(_ bytes: inout [UInt8], _ string: String) {
        let stringBytes = [UInt8](string.utf8)
        appendU64(&bytes, UInt64(stringBytes.count))
        bytes.append(contentsOf: stringBytes)
    }

    private static func appendFlag(_ bytes: inout [UInt8], _ value: Bool) {
        appendU64(&bytes, value ? 1 : 0)
    }

    private static func appendOptionalString(_ bytes: inout [UInt8], _ string: String?) {
        appendU64(&bytes, string == nil ? 0 : 1)
        appendString(&bytes, string ?? "")
    }

    /// The operation table suffix is static, so it is encoded once and shared
    /// by every query.
    private static let encodedOperations: [UInt8] = {
        var bytes: [UInt8] = []
        appendU64(&bytes, UInt64(JVMTextOperation.operations.count))
        for operation in JVMTextOperation.operations {
            appendString(&bytes, operation.name)
            appendString(&bytes, operation.receiver)
            appendU64(&bytes, UInt64(operation.parameters.count))
            for parameter in operation.parameters {
                appendString(&bytes, parameter.type.descriptor)
                appendFlag(&bytes, parameter.variadic)
                appendFlag(&bytes, parameter.fallback != nil)
            }
        }
        return bytes
    }()

    static func encodeQuery(library: LibraryFacts?, query: Query) -> [UInt8] {
        var bytes: [UInt8] = []
        if let library {
            appendU64(&bytes, 1)
            appendU64(&bytes, library.adaptation)
            appendFlag(&bytes, library.hasExtensionReceiver)
            appendFlag(&bytes, library.methodIsStatic)
            appendFlag(&bytes, library.methodIsConstructor)
            appendFlag(&bytes, library.methodIsSuspend)
            appendString(&bytes, library.owner)
            appendString(&bytes, library.name)
            appendFlag(&bytes, library.anyVarargDeclarations)
        } else {
            appendU64(&bytes, 0)
        }
        appendOptionalString(&bytes, query.sourcePath)
        appendOptionalString(&bytes, query.receiverReferenceName)
        appendFlag(&bytes, query.receiverIsNullable)
        appendString(&bytes, query.functionName)
        appendU64(&bytes, UInt64(query.parameterDescriptors.count))
        for descriptor in query.parameterDescriptors {
            appendString(&bytes, descriptor)
        }
        return bytes
    }

    /// Runs the Lean selection. Returns nil only when the bridge itself is
    /// unavailable or produces a malformed answer; a legitimate non-match is
    /// `.none`.
    static func select(library: LibraryFacts?, query: Query) -> Decision? {
        let input = TextReferenceSelectionInput(bytes: encodeQuery(library: library, query: query) + encodedOperations)
        guard let result = LeanParser.runScan(input, capacityBoost: 0),
              result.valid == 1
        else { return nil }
        switch result.decision {
        case 0: return Decision.none
        case 1: return .charIteratorNext
        case 2: return .facade
        case 3:
            guard result.operationIndexPlusOne > 0 else { return nil }
            let index = Int(result.operationIndexPlusOne - 1)
            guard index < JVMTextOperation.operations.count else { return nil }
            return .operation(index)
        default: return nil
        }
    }

    static func authoritativeSelect(library: LibraryFacts?, query: Query) -> Decision {
        requireLeanResult(select(library: library, query: query))
    }
}
