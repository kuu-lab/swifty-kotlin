/// Kotlin classes have single inheritance, so a `where` clause combining two or more
/// class-kind upper bounds (as opposed to interfaces) that share no subtype relationship
/// in either direction is unsatisfiable by any concrete type (e.g. `where T : Int, T :
/// String`). Unlike the call-site check (`KSWIFTK-SEMA-BOUND` in Resolution+Inference.swift),
/// which validates that a given type *argument* satisfies a type parameter's bounds, this
/// flags the *declaration* itself as unsatisfiable regardless of how it is ever used.
///
/// This runs as a validation pass *after* `bindInheritanceEdges` rather than inline during
/// header collection: header collection resolves a type parameter's bounds before class
/// inheritance edges are bound, so checking immediately would see every not-yet-linked class
/// pair as unrelated and misfire on ordinary subtype-related bounds (e.g. `where T : Base, T :
/// Derived`). `collectFunctionTypeParameters`/`registerNominalTypeParameters` only record the
/// symbol via `SymbolTable.recordTypeParameterForBoundConflictCheck`; this pass consumes that
/// list once inheritance edges are available.
extension DataFlowSemaPhase {
    func validateTypeParameterUpperBounds(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        diagnostics: DiagnosticEngine,
        precompiledFiles: Set<FileID> = []
    ) {
        for pending in symbols.typeParametersPendingBoundConflictCheck() {
            if let site = pending.declSite, precompiledFiles.contains(site.start.file) { continue }
            guard let typeParamInfo = symbols.symbol(pending.symbol) else {
                continue
            }
            Self.checkConflictingClassUpperBounds(
                typeParamName: typeParamInfo.name,
                bounds: symbols.typeParameterUpperBounds(for: pending.symbol),
                declSite: pending.declSite,
                symbols: symbols,
                types: types,
                interner: interner,
                diagnostics: diagnostics
            )
        }

        let argumentBoundsValidator = TypeArgumentBoundsValidator(symbols: symbols, types: types, diagnostics: diagnostics)
        for pending in symbols.typeArgumentBoundChecksPendingValidation() {
            // Imported declaration stubs may erase inaccessible or raw parents.
            // The classfile already validated its declaration; source uses are checked.
            if let range = pending.range, precompiledFiles.contains(range.start.file) { continue }
            argumentBoundsValidator.validate(
                symbol: pending.symbol,
                arguments: pending.arguments,
                range: pending.range,
                allowsTypeParameterArguments: pending.allowsTypeParameterArguments
            )
        }
    }

    static func checkConflictingClassUpperBounds(
        typeParamName: InternedString,
        bounds: [TypeID],
        declSite: SourceRange?,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        diagnostics: DiagnosticEngine
    ) {
        guard let conflict = LeanParser.firstConflictingClassUpperBounds(
            count: bounds.count,
            diagnostics: diagnostics,
            at: declSite,
            kindAt: { index in
                switch types.kind(of: bounds[index]) {
                case .primitive:
                    .primitive
                case .stringStruct:
                    .stringStruct
                case let .classType(classType):
                    symbols.symbol(classType.classSymbol)?.kind == .interface ? .interfaceType : .classType
                default:
                    .other
                }
            },
            isSubtype: { left, right in
                types.isSubtype(bounds[left], bounds[right])
            }
        ) else {
            return
        }
        let lhsName = types.displayName(of: bounds[conflict.left], symbols: symbols, interner: interner)
        let rhsName = types.displayName(of: bounds[conflict.right], symbols: symbols, interner: interner)
        diagnostics.error(
            "KSWIFTK-SEMA-0305",
            "Type parameter '\(interner.resolve(typeParamName))' has conflicting upper bounds: " +
                "'\(lhsName)' and '\(rhsName)' cannot both be satisfied by any single type.",
            range: declSite
        )
    }
}
