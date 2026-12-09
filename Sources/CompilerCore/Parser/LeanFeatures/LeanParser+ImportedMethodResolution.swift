import Foundation

extension LeanParser {
    struct ImportedMethodShape {
        let arity: Int
        let isSuspend: Bool

        fileprivate var arityWord: UInt64 { UInt64(bitPattern: Int64(arity)) }
        fileprivate var tag: UInt64 { isSuspend ? 2 : 1 }
    }

    struct ImportedMethodCandidate {
        enum CompactBinding {
            case absent
            case other
            case function(ImportedMethodShape, signature: String?)
        }

        let symbol: SymbolID
        let compact: CompactBinding
        let shellShape: ImportedMethodShape?
    }

    private final class ImportedMethodLookup {
        let candidates: [ImportedMethodCandidate]
        let requestedSignature: String?
        let loadShape: (SymbolID) -> ImportedMethodShape?
        let mangle: (SymbolID) -> String
        var signatureBytes: NSData?

        init(
            candidates: [ImportedMethodCandidate],
            requestedSignature: String?,
            loadShape: @escaping (SymbolID) -> ImportedMethodShape?,
            mangle: @escaping (SymbolID) -> String
        ) {
            self.candidates = candidates
            self.requestedSignature = requestedSignature
            self.loadShape = loadShape
            self.mangle = mangle
        }
    }

    private typealias ReadImportedSignature = @convention(c) (
        UnsafeMutableRawPointer, UInt8, Int, UnsafeMutablePointer<Int>
    ) -> UnsafeRawPointer?
    private typealias LoadImportedMethodShape = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt64
    private typealias ResolveImportedMethod = @convention(c) (
        UnsafePointer<UInt64>?, Int, UInt64, UInt8, UnsafeMutableRawPointer,
        ReadImportedSignature, LoadImportedMethodShape
    ) -> UInt64

    private static let resolveImportedMethodEntry = featureSymbol(
        "kswiftk_lean_parser_resolve_imported_method", as: ResolveImportedMethod.self
    )

    static func resolveImportedMethod(
        shape: ImportedMethodShape,
        typeSignature: String?,
        candidates: [ImportedMethodCandidate],
        loadShape: (SymbolID) -> ImportedMethodShape?,
        mangle: (SymbolID) -> String
    ) -> SymbolID? {
        let resolve = requireLeanResult(resolveImportedMethodEntry)
        // Each row holds the symbol ID, compact binding tag and arity, and shell shape tag and arity.
        var words: [UInt64] = []
        words.reserveCapacity(candidates.count * 5)
        for candidate in candidates {
            words.append(UInt64(candidate.symbol.rawValue))
            switch candidate.compact {
            case .absent:
                words.append(contentsOf: [0, 0])
            case .other:
                words.append(contentsOf: [1, 0])
            case let .function(shape, _):
                words.append(contentsOf: [shape.tag + 1, shape.arityWord])
            }
            words.append(candidate.shellShape?.tag ?? 0)
            words.append(candidate.shellShape?.arityWord ?? 0)
        }

        let result = withoutActuallyEscaping(loadShape) { loadShape in
            withoutActuallyEscaping(mangle) { mangle in
                let lookup = ImportedMethodLookup(
                    candidates: candidates, requestedSignature: typeSignature,
                    loadShape: loadShape, mangle: mangle
                )
                return withExtendedLifetime(lookup) {
                    words.withUnsafeBufferPointer { buffer in
                        resolve(
                            buffer.baseAddress, candidates.count, shape.arityWord, shape.isSuspend ? 1 : 0,
                            Unmanaged.passUnretained(lookup).toOpaque(),
                            readImportedSignature, loadImportedMethodShape
                        )
                    }
                }
            }
        }
        precondition(result <= UInt64(candidates.count), "Invalid Lean imported method resolution result")
        return result == 0 ? nil : candidates[Int(result) - 1].symbol
    }

    private static let readImportedSignature: ReadImportedSignature = { context, source, index, count in
        let lookup = Unmanaged<ImportedMethodLookup>.fromOpaque(context).takeUnretainedValue()
        let signature: String?
        switch source {
        case 0:
            signature = lookup.requestedSignature
        case 1:
            if case let .function(_, compactSignature) = lookup.candidates[index].compact {
                signature = compactSignature
            } else {
                signature = nil
            }
        case 2:
            signature = lookup.mangle(lookup.candidates[index].symbol)
        default:
            preconditionFailure("Invalid Lean imported method signature source")
        }
        guard let signature, !signature.isEmpty else {
            count.pointee = 0
            return nil
        }
        // Swift String equality accepts canonically equivalent Unicode spellings.
        let bytes = Data(signature.precomposedStringWithCanonicalMapping.utf8) as NSData
        lookup.signatureBytes = bytes
        count.pointee = bytes.length
        return bytes.bytes
    }

    private static let loadImportedMethodShape: LoadImportedMethodShape = { context, index in
        let lookup = Unmanaged<ImportedMethodLookup>.fromOpaque(context).takeUnretainedValue()
        guard let shape = lookup.loadShape(lookup.candidates[index].symbol) else { return .max }
        return (shape.arityWord << 1) | (shape.isSuspend ? 1 : 0)
    }
}
