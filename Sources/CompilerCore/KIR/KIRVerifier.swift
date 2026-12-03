import Foundation
import RuntimeABI

struct KIRVerificationFailure: Equatable {
    enum Kind: Equatable {
        case duplicateLabel
        case undefinedJumpTarget
        case undefinedRegisterRead
        case instructionLocationCountMismatch
        case unresolvableCallee
    }

    let kind: Kind
    let message: String
}

struct KIRVerifier {
    static var isEnabled: Bool {
        if let override = ProcessInfo.processInfo.environment["KSWIFTK_KIR_VERIFY"] {
            if override == "1" { return true }
            if override == "0" { return false }
        }
        #if DEBUG
        return true
        #else
        return false
        #endif
    }

    private static let maxFailuresPerFunction = 20

    static func verify(
        module: KIRModule,
        symbols: SymbolTable?,
        interner: StringInterner
    ) -> [KIRVerificationFailure] {
        var moduleFunctionNames: Set<InternedString> = []
        var moduleFunctionSymbols: Set<SymbolID> = []
        var moduleFunctionParameterSymbols: Set<SymbolID> = []
        for decl in module.arena.declarations {
            guard case let .function(function) = decl else { continue }
            moduleFunctionNames.insert(function.name)
            moduleFunctionSymbols.insert(function.symbol)
            moduleFunctionParameterSymbols.formUnion(function.params.map(\.symbol))
        }
        let runtimeCalleeNames = Set(RuntimeABISpec.allFunctions.lazy.map(\.name))
            .union(RuntimeABISpec.compilerInternalNonThrowingCalleeNames)
            .union(RuntimeABISpec.compilerInternalBuiltinCalleeNames)

        var failures: [KIRVerificationFailure] = []
        for decl in module.arena.declarations {
            guard case let .function(function) = decl else { continue }
            verify(
                function: function,
                module: module,
                moduleFunctionNames: moduleFunctionNames,
                moduleFunctionSymbols: moduleFunctionSymbols,
                moduleFunctionParameterSymbols: moduleFunctionParameterSymbols,
                runtimeCalleeNames: runtimeCalleeNames,
                symbols: symbols,
                interner: interner,
                into: &failures
            )
        }
        return failures
    }

    private static func verify(
        function: KIRFunction,
        module: KIRModule,
        moduleFunctionNames: Set<InternedString>,
        moduleFunctionSymbols: Set<SymbolID>,
        moduleFunctionParameterSymbols: Set<SymbolID>,
        runtimeCalleeNames: Set<String>,
        symbols: SymbolTable?,
        interner: StringInterner,
        into failures: inout [KIRVerificationFailure]
    ) {
        let functionName = interner.resolve(function.name)
        var emitted = 0
        func report(_ kind: KIRVerificationFailure.Kind, _ index: Int?, _ message: String) {
            guard emitted < maxFailuresPerFunction else { return }
            emitted += 1
            failures.append(KIRVerificationFailure(
                kind: kind,
                message: "\(functionName): \(message)"
            ))
        }

        var definedExprs: Set<KIRExprID> = []
        for instruction in function.body {
            switch instruction {
            case let .constValue(result, _),
                 let .binary(_, _, _, result),
                 let .unary(_, _, result),
                 let .nullAssert(_, result),
                 let .loadGlobal(result, _):
                definedExprs.insert(result)
            case let .call(_, _, _, result, _, thrownResult, _, _),
                 let .virtualCall(_, _, _, _, result, _, thrownResult, _):
                if let result { definedExprs.insert(result) }
                if let thrownResult { definedExprs.insert(thrownResult) }
            case let .copy(_, to):
                definedExprs.insert(to)
            default:
                break
            }
        }

        if function.instructionLocations.count != function.body.count {
            report(
                .instructionLocationCountMismatch,
                nil,
                "instructionLocations has \(function.instructionLocations.count) entries for \(function.body.count) instructions"
            )
        }

        // Merge the ordered label failures into the same diagnostic budget as the
        // other checks. Only the first budget-sized prefix can contribute.
        let labelBudget = maxFailuresPerFunction - emitted
        let labelFailures = LeanKIRLabelVerifier.leanFailureIndices(
            in: function.body, inlineOnly: function.isInlineOnly, limit: labelBudget
        ) ?? LeanKIRLabelVerifier.fallbackFailureIndices(
            in: function.body, inlineOnly: function.isInlineOnly, limit: labelBudget
        )
        var labelFailureIndices = labelFailures.makeIterator()
        var nextLabelFailure = labelFailureIndices.next()
        for (index, instruction) in function.body.enumerated() {
            let failedLabelCheck = nextLabelFailure == index
            if failedLabelCheck { nextLabelFailure = labelFailureIndices.next() }
            switch instruction {
            case let .label(id) where failedLabelCheck:
                report(.duplicateLabel, index, "duplicate label \(id)")
            case let .jump(target) where failedLabelCheck:
                report(.undefinedJumpTarget, index, "jump to undefined label \(target)")
            case let .jumpIfEqual(lhs, rhs, target):
                if failedLabelCheck {
                    report(.undefinedJumpTarget, index, "jumpIfEqual to undefined label \(target)")
                }
                checkRead(lhs, index: index, definedExprs: definedExprs, module: module, report: report)
                checkRead(rhs, index: index, definedExprs: definedExprs, module: module, report: report)
            case let .jumpIfNotNull(value, target):
                if failedLabelCheck {
                    report(.undefinedJumpTarget, index, "jumpIfNotNull to undefined label \(target)")
                }
                checkRead(value, index: index, definedExprs: definedExprs, module: module, report: report)
            case let .binary(_, lhs, rhs, _):
                checkRead(lhs, index: index, definedExprs: definedExprs, module: module, report: report)
                checkRead(rhs, index: index, definedExprs: definedExprs, module: module, report: report)
            case let .unary(_, operand, _):
                checkRead(operand, index: index, definedExprs: definedExprs, module: module, report: report)
            case let .nullAssert(operand, _):
                checkRead(operand, index: index, definedExprs: definedExprs, module: module, report: report)
            case let .call(symbol, callee, arguments, _, _, _, _, _):
                for argument in arguments {
                    checkRead(argument, index: index, definedExprs: definedExprs, module: module, report: report)
                }
                if !isResolvableCallee(
                    callee: callee,
                    symbol: symbol,
                    moduleFunctionParameterSymbols: moduleFunctionParameterSymbols,
                    moduleFunctionNames: moduleFunctionNames,
                    moduleFunctionSymbols: moduleFunctionSymbols,
                    runtimeCalleeNames: runtimeCalleeNames,
                    symbols: symbols,
                    interner: interner
                ) {
                    report(
                        .unresolvableCallee,
                        index,
                        "call to '\(interner.resolve(callee))' does not resolve to a module function, an external link name, or a runtime ABI function"
                    )
                }
            case let .virtualCall(_, _, receiver, arguments, _, _, _, _):
                checkRead(receiver, index: index, definedExprs: definedExprs, module: module, report: report)
                for argument in arguments {
                    checkRead(argument, index: index, definedExprs: definedExprs, module: module, report: report)
                }
            case let .copy(from, _):
                checkRead(from, index: index, definedExprs: definedExprs, module: module, report: report)
            case let .storeGlobal(value, _):
                checkRead(value, index: index, definedExprs: definedExprs, module: module, report: report)
            case let .rethrow(value):
                checkRead(value, index: index, definedExprs: definedExprs, module: module, report: report)
            case let .returnIfEqual(lhs, rhs):
                checkRead(lhs, index: index, definedExprs: definedExprs, module: module, report: report)
                checkRead(rhs, index: index, definedExprs: definedExprs, module: module, report: report)
            case let .returnValue(value):
                checkRead(value, index: index, definedExprs: definedExprs, module: module, report: report)
            case let .nonLocalReturn(value, _):
                if let value {
                    checkRead(value, index: index, definedExprs: definedExprs, module: module, report: report)
                }
            default:
                break
            }
        }
    }

    private static func checkRead(
        _ exprID: KIRExprID,
        index: Int,
        definedExprs: Set<KIRExprID>,
        module: KIRModule,
        report: (KIRVerificationFailure.Kind, Int?, String) -> Void
    ) {
        if definedExprs.contains(exprID) { return }
        if let kind = module.arena.expr(exprID), case let .temporary(raw) = kind {
            // `ImportedInlineKIRMaterializer` maps imported-body IDs that have
            // no defining instruction (implicit exception slots observed only
            // by throw checks) to the `.temporary(0)` sentinel; codegen emits
            // it as the constant-zero fallback, so the read is legal.
            if raw == 0 { return }
            report(.undefinedRegisterRead, index, "expression \(exprID.rawValue) is read but never defined in this function")
        }
    }

    private static func isResolvableCallee(
        callee: InternedString,
        symbol: SymbolID?,
        moduleFunctionParameterSymbols: Set<SymbolID>,
        moduleFunctionNames: Set<InternedString>,
        moduleFunctionSymbols: Set<SymbolID>,
        runtimeCalleeNames: Set<String>,
        symbols: SymbolTable?,
        interner: StringInterner
    ) -> Bool {
        if moduleFunctionNames.contains(callee) { return true }
        if let symbol {
            if moduleFunctionSymbols.contains(symbol) { return true }
            // Inline expansion and generated adapters can retain a source
            // lambda parameter symbol in a copied body, even when that body
            // is not the KIR function that originally declared the parameter.
            // Such symbols are absent from Sema's table but still resolve to
            // local function values in the generated code.
            if moduleFunctionParameterSymbols.contains(symbol) { return true }
            if let linkName = symbols?.externalLinkName(for: symbol), !linkName.isEmpty {
                return true
            }
            if SyntheticSymbolScheme.isSyntheticCallTarget(symbol) { return true }
            if let symbols {
                if let kind = symbols.symbol(symbol)?.kind {
                    switch kind {
                    case .function, .constructor, .valueParameter, .local,
                         .property, .field, .backingField:
                        return true
                    default:
                        break
                    }
                }
            } else {
                return true
            }
        }
        let calleeName = interner.resolve(callee)
        if runtimeCalleeNames.contains(calleeName) { return true }
        if calleeName.hasPrefix(RuntimeABISpec.compilerGeneratedLinkNamePrefix) {
            return true
        }
        if symbol == nil,
           let symbols,
           symbols.lookupByShortName(callee).contains(where: {
               let kind = symbols.symbol($0)?.kind
               return kind == .function || kind == .constructor
           })
        {
            return true
        }
        if symbol == nil,
           calleeName.hasSuffix("$default"),
           let symbols,
           symbols.lookupByShortName(
               interner.intern(String(calleeName.dropLast("$default".count)))
           ).contains(where: {
               let kind = symbols.symbol($0)?.kind
               return kind == .function || kind == .constructor
           })
        {
            return true
        }
        return false
    }
}
