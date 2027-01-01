final class LocalVariableStabilityAnalyzer {
    private var analyzedRoots: Set<ExprID> = []
    private var declarations: Set<ExprID> = []
    private var reassigned: [ExprID: Set<ExprID>] = [:]
    var inPlaceLambdaScopes: Set<ExprID> = []
    private var mutationValues: [ExprID: [ExprID: (scopes: [ExprID], value: ExprID?)]] = [:]
    private var mutationScopes: [ExprID: Set<[ExprID]>] = [:]
    var currentLocalFunctionScope: ExprID?
    private var closureScopes: [ExprID] = []
    private var flowBarrierScopes: [ExprID] = []
    private var flowBarrierReassignments: [ExprID: [ExprID: Set<ExprID>]] = [:]
    private var lambdaCalls: [ExprID: (call: ExprID, argument: Int)] = [:]
    private var declarationDepths: [ExprID: Int] = [:]

    func isMutatedInClosure(_ declaration: ExprID, sema: SemaModule) -> Bool {
        (mutationScopes[declaration] ?? []).contains { isDeferredMutation($0, sema: sema) }
    }

    func closureWritesPreserve(
        _ declaration: ExprID, type: TypeID, ast: ASTModule,
        sema: SemaModule, localSymbols: Set<SymbolID>
    ) -> Bool {
        let writes = (mutationValues[declaration] ?? [:]).map { _, mutation in
            let deferred = isDeferredMutation(mutation.scopes, sema: sema)
            var hasValue = false
            var capturesEmpty = false
            var typeOk = false
            var subtypeOk = false
            if deferred, let value = mutation.value {
                hasValue = true
                // Lambda inference may retain declaration-time flow facts for a
                // mutable capture, including immutable aliases derived from it. Local
                // reads therefore cannot yet prove a deferred stored value.
                capturesEmpty = CaptureAnalyzer().collectCapturedOuterSymbols(
                    in: value, ast: ast, sema: sema, outerSymbols: localSymbols,
                    skipNestedClosures: false
                ).isEmpty
                if capturesEmpty, let valueType = sema.bindings.exprType(for: value),
                   valueType != sema.types.errorType
                {
                    typeOk = true
                    if case .lambdaLiteral = ast.arena.expr(value), case .functionType = sema.types.kind(of: valueType) {
                        capturesEmpty = sema.bindings.captureSymbolsByExpr[value]?.isEmpty == true
                        subtypeOk = sema.types.isSubtype(sema.types.makeNonNullable(valueType), type)
                    } else {
                        subtypeOk = sema.types.isSubtype(valueType, type)
                    }
                }
            }
            return LeanClosureWritesPreservePlanner.WriteEvidenceInput(
                deferred: deferred, hasValue: hasValue, capturesEmpty: capturesEmpty,
                typeOk: typeOk, subtypeOk: subtypeOk
            )
        }
        return LeanClosureWritesPreservePlanner.preserve(writes: writes)
    }

    private func isDeferredMutation(_ scopes: [ExprID], sema: SemaModule) -> Bool {
        let words = scopes.map { scope -> UInt64 in
            if scope == currentLocalFunctionScope { return 1 }
            if inPlaceLambdaScopes.contains(scope) { return 2 }
            guard let site = lambdaCalls[scope],
                  let binding = sema.bindings.callBinding(for: site.call),
                  let parameterIndex = binding.parameterMapping[site.argument]
            else { return 0 }
            let parameter = inPlaceParameterEvidence(parameterIndex, function: binding.chosenCallee, sema: sema)
            return UInt64(parameter.hasParameter ? 1 : 0) << 2
                | UInt64(parameter.isInline ? 1 : 0) << 3
                | UInt64(parameter.allowsNonLocalReturn ? 1 : 0) << 4
                | UInt64(parameter.hasCallsInPlaceEffect ? 1 : 0) << 5
        }
        return requireLeanResult(LeanParser.runScan(DeferredMutationInput(words: words))).isDeferred
    }

    func isInPlaceParameter(_ index: Int, function: SymbolID, sema: SemaModule) -> Bool {
        let input = inPlaceParameterEvidence(index, function: function, sema: sema)
        return requireLeanResult(LeanParser.bindings?.scalars.inPlaceParameter.call(input)).isInPlace
    }

    private func inPlaceParameterEvidence(_ index: Int, function: SymbolID, sema: SemaModule) -> InPlaceParameterInput {
        guard let signature = sema.symbols.functionSignature(for: function),
              signature.valueParameterSymbols.indices.contains(index)
        else {
            return InPlaceParameterInput(hasParameter: false, isInline: false, allowsNonLocalReturn: false, hasCallsInPlaceEffect: false)
        }
        let isInline = sema.symbols.symbol(function)?.flags.contains(.inlineFunction) == true
        let allowsNonLocalReturn = signature.valueParameterAllowsNonLocalReturn.indices.contains(index)
            && signature.valueParameterAllowsNonLocalReturn[index]
        let parameter = signature.valueParameterSymbols[index]
        let hasCallsInPlaceEffect = sema.symbols.contractCallsInPlaceEffects(for: function)
            .contains { $0.parameterSymbol == parameter }
        return InPlaceParameterInput(
            hasParameter: true, isInline: isInline, allowsNonLocalReturn: allowsNonLocalReturn,
            hasCallsInPlaceEffect: hasCallsInPlaceEffect
        )
    }

    func isNeverReassigned(_ declaration: ExprID) -> Bool {
        declarations.contains(declaration) && (reassigned[declaration] ?? []).isEmpty
    }

    func isReassigned(_ declaration: ExprID, within expression: ExprID) -> Bool {
        guard let assignments = flowBarrierReassignments[expression]?[declaration] else { return false }
        let active = reassigned[declaration] ?? []
        return assignments.contains { active.contains($0) }
    }

    /// A resolved in-place compound assignment mutates the receiver without rebinding
    /// the local, so it is not a reassignment for stability purposes. Deferred writes
    /// stay recorded as closure mutations: kotlinc still rejects member smart casts on
    /// a local mutated in a capturing closure even when the write resolves to an
    /// in-place `plusAssign` family operator.
    func markCompoundAssignmentAsInPlace(_ expression: ExprID, declaration: ExprID) {
        guard var active = reassigned[declaration], active.contains(expression) else { return }
        active.remove(expression)
        if active.isEmpty {
            reassigned.removeValue(forKey: declaration)
        } else {
            reassigned[declaration] = active
        }
    }

    func analyze(_ body: FunctionBody, ast: ASTModule) {
        let roots: [ExprID] = switch body {
        case let .block(expressions, _): expressions
        case let .expr(expression, _): [expression]
        case .unit: []
        }
        analyze(roots, ast: ast)
    }

    func analyze(_ roots: [ExprID], ast: ASTModule) {
        guard roots.contains(where: { !analyzedRoots.contains($0) }) else { return }
        var locals: [InternedString: ExprID] = [:]
        for root in roots {
            visit(root, ast: ast, locals: &locals)
            analyzedRoots.insert(root)
        }
    }

    private func visitBody(_ body: FunctionBody, ast: ASTModule, locals: [InternedString: ExprID]) {
        var scope = locals
        switch body {
        case let .block(expressions, _):
            for expression in expressions { visit(expression, ast: ast, locals: &scope) }
        case let .expr(expression, _):
            visit(expression, ast: ast, locals: &scope)
        case .unit: break
        }
    }

    private func visitParameters(_ parameters: [ValueParamDecl], ast: ASTModule, locals: inout [InternedString: ExprID]) {
        for parameter in parameters {
            if let value = parameter.defaultValue { visit(value, ast: ast, locals: &locals) }
            locals.removeValue(forKey: parameter.name)
        }
    }

    private func visit(_ id: ExprID, ast: ASTModule, locals: inout [InternedString: ExprID]) {
        guard let expression = ast.arena.expr(id) else { return }
        analyzedRoots.insert(id)
        func scoped(_ child: ExprID, hiding names: [InternedString] = []) {
            var scope = locals
            for name in names { scope.removeValue(forKey: name) }
            visit(child, ast: ast, locals: &scope)
        }
        func children(_ expressions: [ExprID]) {
            for expression in expressions { visit(expression, ast: ast, locals: &locals) }
        }
        func recordLambdaArguments(_ args: [CallArgument]) {
            for (index, argument) in args.enumerated() {
                if case .lambdaLiteral = ast.arena.expr(argument.expr) {
                    lambdaCalls[argument.expr] = (id, index)
                }
            }
        }
        switch expression {
        case let .localDecl(name, _, _, initializer, _, _, _):
            if let initializer { children([initializer]) }
            declarations.insert(id)
            declarationDepths[id] = closureScopes.count
            locals[name] = id
        case let .destructuringDecl(names, _, initializer, _):
            children([initializer])
            declarations.insert(id)
            declarationDepths[id] = closureScopes.count
            for name in names.compactMap({ $0 }) { locals[name] = id }
        case let .localAssign(name, value, _), let .compoundAssign(_, name, value, _):
            if let declaration = locals[name] {
                reassigned[declaration, default: []].insert(id)
                for scope in flowBarrierScopes {
                    flowBarrierReassignments[scope, default: [:]][declaration, default: []].insert(id)
                }
                if let depth = declarationDepths[declaration], depth < closureScopes.count {
                    let scopes = Array(closureScopes.dropFirst(depth))
                    mutationScopes[declaration, default: []].insert(scopes)
                    if case .localAssign = expression {
                        mutationValues[declaration, default: [:]][id] = (scopes, value)
                    } else {
                        mutationValues[declaration, default: [:]][id] = (scopes, nil)
                    }
                }
            }
            children([value])
        case let .blockExpr(statements, trailing, _):
            var scope = locals
            for child in statements + (trailing.map { [$0] } ?? []) {
                visit(child, ast: ast, locals: &scope)
            }
        case let .lambdaLiteral(params, body, _, _):
            closureScopes.append(id)
            scoped(body, hiding: params)
            closureScopes.removeLast()
        case let .localFunDecl(_, _, params, _, body, _, _, _, _):
            closureScopes.append(id)
            var scope = locals
            visitParameters(params, ast: ast, locals: &scope)
            visitBody(body, ast: ast, locals: scope)
            closureScopes.removeLast()
        case let .forExpr(variable, iterable, body, _, _):
            children([iterable])
            flowBarrierScopes.append(id)
            scoped(body, hiding: variable.map { [$0] } ?? [])
            flowBarrierScopes.removeLast()
        case let .forDestructuringExpr(names, iterable, body, _, _):
            children([iterable])
            flowBarrierScopes.append(id)
            scoped(body, hiding: names.compactMap { $0 })
            flowBarrierScopes.removeLast()
        case let .whileExpr(condition, body, _, _):
            flowBarrierScopes.append(id)
            children([condition])
            scoped(body)
            flowBarrierScopes.removeLast()
        case let .doWhileExpr(body, condition, _, _):
            flowBarrierScopes.append(id)
            scoped(body)
            scoped(condition)
            flowBarrierScopes.removeLast()
        case let .ifExpr(condition, thenBody, elseBody, _):
            children([condition])
            scoped(thenBody)
            if let elseBody { scoped(elseBody) }
        case let .whenExpr(subject, branches, elseBody, _):
            var scope = locals
            if let subject { visit(subject, ast: ast, locals: &scope) }
            for branch in branches {
                var branchScope = scope
                for child in branch.conditions + (branch.guard_.map { [$0] } ?? []) + [branch.body] {
                    visit(child, ast: ast, locals: &branchScope)
                }
            }
            if let elseBody { visit(elseBody, ast: ast, locals: &scope) }
        case let .tryExpr(body, catches, finallyBody, _):
            scoped(body)
            for clause in catches { scoped(clause.body, hiding: clause.paramName.map { [$0] } ?? []) }
            if let finallyBody { scoped(finallyBody) }
        case let .call(callee, _, args, _):
            recordLambdaArguments(args)
            visit(callee, ast: ast, locals: &locals)
            for argument in args {
                flowBarrierScopes.append(argument.expr)
                visit(argument.expr, ast: ast, locals: &locals)
                flowBarrierScopes.removeLast()
            }
        case let .memberCall(receiver, _, _, args, _), let .safeMemberCall(receiver, _, _, args, _):
            recordLambdaArguments(args)
            children([receiver] + args.map(\.expr))
        case let .memberAssign(receiver, _, value, _), let .safeMemberAssign(receiver, _, value, _),
             let .memberCompoundAssign(_, receiver, _, value, _):
            children([receiver, value])
        case let .indexedAccess(receiver, indices, _):
            children([receiver] + indices)
        case let .indexedAssign(receiver, indices, value, _), let .indexedCompoundAssign(_, receiver, indices, value, _):
            children([receiver] + indices + [value])
        case let .binary(_, lhs, rhs, _), let .inExpr(lhs, rhs, _), let .notInExpr(lhs, rhs, _):
            children([lhs, rhs])
        case let .unaryExpr(_, value, _), let .isCheck(value, _, _, _), let .asCast(value, _, _, _),
             let .nullAssert(value, _), let .throwExpr(value, _):
            children([value])
        case let .returnExpr(value, _, _), let .callableRef(value, _, _):
            if let value { children([value]) }
        case let .stringTemplate(parts, _):
            for part in parts {
                if case let .expression(value) = part { children([value]) }
            }
        case let .objectLiteral(_, declaration, _):
            closureScopes.append(id)
            if let declaration { visitNominal(declaration, ast: ast, locals: locals) }
            closureScopes.removeLast()
        case let .localNominalDecl(declaration, _):
            closureScopes.append(id)
            visitNominal(declaration, ast: ast, locals: locals)
            closureScopes.removeLast()
        case .nullLiteral, .intLiteral, .longLiteral, .uintLiteral, .ulongLiteral, .floatLiteral, .doubleLiteral,
             .charLiteral, .boolLiteral, .stringLiteral, .nameRef, .breakExpr, .continueExpr, .superRef, .thisRef:
            break
        }
    }

    private func visitNominal(_ id: DeclID, ast: ASTModule, locals: [InternedString: ExprID]) {
        guard let declaration = ast.arena.decl(id) else { return }
        let functions: [DeclID]
        let properties: [DeclID]
        let initBlocks: [FunctionBody]
        let arguments: [ExprID]
        let nestedDeclarations: [DeclID]
        let constructors: [ConstructorDecl]
        var scope = locals
        switch declaration {
        case let .classDecl(decl):
            functions = decl.memberFunctions
            properties = decl.memberProperties
            initBlocks = decl.initBlocks + decl.enumEntries.flatMap(\.initBlocks)
            constructors = decl.secondaryConstructors
            arguments = decl.superTypeEntries.flatMap(\.constructorArgs).map(\.expr)
                + decl.superTypeEntries.compactMap(\.delegateExpression)
            nestedDeclarations = decl.nestedClasses + decl.nestedObjects
            visitParameters(decl.primaryConstructorParams, ast: ast, locals: &scope)
        case let .objectDecl(decl):
            functions = decl.memberFunctions
            properties = decl.memberProperties
            initBlocks = decl.initBlocks
            constructors = []
            arguments = decl.superTypeConstructorArgs.map(\.expr)
            nestedDeclarations = decl.nestedClasses + decl.nestedObjects
        default: return
        }
        for property in properties {
            if case let .propertyDecl(decl) = ast.arena.decl(property) { scope.removeValue(forKey: decl.name) }
        }
        for argument in arguments { visit(argument, ast: ast, locals: &scope) }
        for function in functions {
            guard case let .funDecl(decl) = ast.arena.decl(function) else { continue }
            var functionScope = scope
            visitParameters(decl.valueParams, ast: ast, locals: &functionScope)
            visitBody(decl.body, ast: ast, locals: functionScope)
        }
        for constructor in constructors {
            var constructorScope = scope
            visitParameters(constructor.valueParams, ast: ast, locals: &constructorScope)
            for argument in constructor.delegationCall?.args ?? [] {
                visit(argument.expr, ast: ast, locals: &constructorScope)
            }
            visitBody(constructor.body, ast: ast, locals: constructorScope)
        }
        for property in properties {
            guard case let .propertyDecl(decl) = ast.arena.decl(property) else { continue }
            if let initializer = decl.initializer { visit(initializer, ast: ast, locals: &scope) }
            for body in [decl.getter?.body, decl.setter?.body, decl.delegateBody].compactMap({ $0 }) {
                visitBody(body, ast: ast, locals: scope)
            }
        }
        for body in initBlocks { visitBody(body, ast: ast, locals: scope) }
        for nested in nestedDeclarations { visitNominal(nested, ast: ast, locals: scope) }
    }
}
