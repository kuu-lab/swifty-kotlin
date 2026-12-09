extension LeanParser {
    enum CallableInvocationScopeQuery: UInt8 {
        case hasNominalOwner = 0
        case isMemberExtension = 1
        case importCount = 2
        case namedImport = 3
        case isSamePackage = 4
        case hasWildcardImport = 5
    }

    enum NamedCallableImport: UInt {
        case unrelated = 0
        case unaliased = 1
        case matchingAlias = 2
        case differentAlias = 3
    }

    private typealias ScopeQuery = @convention(c) (UnsafeRawPointer, UInt8, UInt) -> UInt
    private typealias ScopeEntry = @convention(c) (UInt8, UnsafeRawPointer, ScopeQuery) -> UInt8
    private static let callableInvocationScopeEntry = featureSymbol(
        "kswiftk_lean_parser_callable_invocation_scope", as: ScopeEntry.self
    )

    static func callableInvocationScopePriority(
        isLocal: Bool, query: (CallableInvocationScopeQuery, Int) -> UInt
    ) -> Int? {
        guard let entry = callableInvocationScopeEntry else { return nil }
        let priority = withoutActuallyEscaping(query) { callback in
            withUnsafePointer(to: callback) { context in
                entry(isLocal ? 1 : 0, context) { context, kind, index in
                    let query = CallableInvocationScopeQuery(rawValue: kind)!
                    return context.assumingMemoryBound(to: ((CallableInvocationScopeQuery, Int) -> UInt).self)
                        .pointee(query, Int(index))
                }
            }
        }
        return priority <= 5 ? Int(priority) : nil
    }
}
