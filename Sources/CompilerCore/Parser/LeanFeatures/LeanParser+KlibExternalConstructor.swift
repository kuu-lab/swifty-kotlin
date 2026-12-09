extension LeanParser {
    enum KlibConstructorArgumentStorage: UInt8 {
        case current = 0
        case pre240 = 1
        case regular = 2
    }

    enum KlibConstructorCompatibility: UInt8 {
        case unknown = 0
        case subtype = 1
        case mismatch = 2
    }

    private struct KlibConstructorFacts {
        let arity: (Int) -> Int?
        let compatibility: (Int, Int) -> KlibConstructorCompatibility
    }

    private typealias KlibConstructorStorageEntry = @convention(c) (UInt8, UInt8) -> UInt8
    private typealias KlibConstructorArity = @convention(c) (UnsafeRawPointer, UInt64) -> UInt64
    private typealias KlibConstructorMatch = @convention(c) (UnsafeRawPointer, UInt64, UInt64) -> UInt8
    private typealias KlibConstructorSelectionEntry = @convention(c) (
        UInt64, UInt64, UnsafeRawPointer, KlibConstructorArity, KlibConstructorMatch
    ) -> UInt64

    private static let klibConstructorStorageEntry = featureSymbol(
        "kswiftk_lean_parser_klib_external_constructor_argument_storage", as: KlibConstructorStorageEntry.self
    )
    private static let klibConstructorSelectionEntry = featureSymbol(
        "kswiftk_lean_parser_klib_external_constructor_select", as: KlibConstructorSelectionEntry.self
    )

    static func klibConstructorArgumentStorage(
        hasCurrent: Bool, hasPre240: Bool
    ) -> KlibConstructorArgumentStorage {
        guard let entry = klibConstructorStorageEntry,
              let storage = KlibConstructorArgumentStorage(rawValue: entry(hasCurrent ? 1 : 0, hasPre240 ? 1 : 0))
        else { preconditionFailure("Lean KLIB constructor argument selection is unavailable") }
        return storage
    }

    static func klibExternalConstructorOverload(
        argumentCount: Int,
        candidateCount: Int,
        arity: (Int) -> Int?,
        compatibility: (Int, Int) -> KlibConstructorCompatibility
    ) -> Int? {
        guard let entry = klibConstructorSelectionEntry else {
            preconditionFailure("Lean KLIB constructor overload selection is unavailable")
        }
        return withoutActuallyEscaping(arity) { arity in
            withoutActuallyEscaping(compatibility) { compatibility in
                let facts = KlibConstructorFacts(arity: arity, compatibility: compatibility)
                let result = withUnsafePointer(to: facts) { pointer in
                    entry(UInt64(argumentCount), UInt64(candidateCount), pointer, { raw, candidate in
                        let facts = raw.assumingMemoryBound(to: KlibConstructorFacts.self).pointee
                        return facts.arity(Int(candidate)).map(UInt64.init) ?? .max
                    }, { raw, candidate, argument in
                        let facts = raw.assumingMemoryBound(to: KlibConstructorFacts.self).pointee
                        return facts.compatibility(Int(candidate), Int(argument)).rawValue
                    })
                }
                precondition(result <= UInt64(candidateCount), "Invalid Lean KLIB constructor selection")
                return result == 0 ? nil : Int(result - 1)
            }
        }
    }
}
