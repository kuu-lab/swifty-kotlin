struct IndependentBodyResult: @unchecked Sendable {
    let declaration: DeclID
    let expressionTypes: [ExprID: TypeID]
    let identifierSymbols: [ExprID: SymbolID]
    let compoundAssignReceiverTypes: [ExprID: TypeID]
    let sourceDeclaredExpectedTypeExpressions: Set<ExprID>
    let diagnostics: [Diagnostic]
    let newTypes: [TypeKind]
    let initialTypeCount: Int
    let localSymbols: [SemaWorkerLocalSymbol]
    let newStrings: [String]
    let initialStringCount: Int
}

private struct IndependentFileInput {
    let file: ASTFile
    let scope: FileScope
    let declarations: [(DeclID, FunDecl, SymbolID, [ExprID])]
}

private final class IndependentBodyInputs: @unchecked Sendable {
    let parent: TypeCheckDriver
    let files: [IndependentFileInput]

    init(parent: TypeCheckDriver, files: [IndependentFileInput]) {
        self.parent = parent
        self.files = files
    }

    func run(_ index: Int) -> [IndependentBodyResult] {
        let input = files[index]
        return IndependentFileWork(
            parent: parent, file: input.file, fileScope: input.scope, declarations: input.declarations
        ).run()
    }
}

private final class IndependentFileWork: @unchecked Sendable {
    let worker: SemaBodyWorker
    var driver: TypeCheckDriver { worker.driver }
    let file: ASTFile
    let declarations: [(DeclID, FunDecl, SymbolID, [ExprID])]
    let initialTypeCount: Int
    let fileScope: FileScope

    init(parent: TypeCheckDriver, file: ASTFile, fileScope: FileScope, declarations: [(DeclID, FunDecl, SymbolID, [ExprID])]) {
        self.file = file
        self.fileScope = fileScope
        self.declarations = declarations
        let worker = SemaBodyWorker(parent: parent)
        self.worker = worker
        let driver = worker.driver
        initialTypeCount = driver.sema.types.internedTypeCount
    }

    func run() -> [IndependentBodyResult] {
        let context = worker.inferenceContext(file: file, scope: fileScope)
        var results: [IndependentBodyResult] = []
        for (declaration, function, symbol, expressions) in declarations {
            let initialSymbolCount = driver.sema.symbols.symbolCount
            let initialStringCount = driver.interner.internedStringCount
            let parameterSymbols = Set(driver.sema.symbols.functionSignature(for: symbol)?.valueParameterSymbols ?? [])
            let expectedLocals = expressions.filter {
                if case .localDecl = driver.ast.arena.expr($0) { return true }
                return false
            }.count
            let checkpoint = driver.diagnostics.checkpoint()
            driver.declChecker.typeCheckFunctionDecl(
                function, symbol: symbol, ctx: context.with(currentDeclSymbol: symbol),
                solver: driver.solver, diagnostics: driver.diagnostics
            )
            let localSymbols = driver.sema.symbols.workerLocalSymbols(since: initialSymbolCount)
            let ownedSymbols = parameterSymbols.union(localSymbols?.map { $0.symbol.id } ?? [])
            var expressionTypes: [ExprID: TypeID] = [:]
            var identifierSymbols: [ExprID: SymbolID] = [:]
            var compoundAssignReceiverTypes: [ExprID: TypeID] = [:]
            for expression in expressions {
                if let type = driver.sema.bindings.exprTypes[expression] {
                    expressionTypes[expression] = type
                }
                if let target = driver.sema.bindings.identifierSymbols[expression] {
                    identifierSymbols[expression] = target
                }
                if let type = driver.sema.bindings.compoundAssignReceiverTypes[expression] {
                    compoundAssignReceiverTypes[expression] = type
                }
            }
            let sourceDeclaredExpectedTypeExpressions =
                driver.sema.bindings.sourceDeclaredExpectedTypeExprIDs.intersection(Set(expressions))
            guard let localSymbols,
                  localSymbols.count == expectedLocals,
                  localSymbols.allSatisfy({ driver.isIndependentScalarType($0.type) }),
                  identifierSymbols.values.allSatisfy(ownedSymbols.contains),
                  driver.sema.bindings.hasOnlyIndependentScalarBindings(
                    allowingSourceDeclaredExpectedTypeExprIDs: Set(expressions)
                  ),
                  driver.diagnostics.diagnostics.isEmpty
            else { return [] }
            results.append(IndependentBodyResult(
                declaration: declaration, expressionTypes: expressionTypes,
                identifierSymbols: identifierSymbols,
                compoundAssignReceiverTypes: compoundAssignReceiverTypes,
                sourceDeclaredExpectedTypeExpressions: sourceDeclaredExpectedTypeExpressions,
                diagnostics: Array(driver.diagnostics.diagnostics.dropFirst(checkpoint)),
                newTypes: driver.sema.types.workerTypeKinds(since: initialTypeCount),
                initialTypeCount: initialTypeCount,
                localSymbols: localSymbols,
                newStrings: driver.interner.workerStrings(since: initialStringCount),
                initialStringCount: initialStringCount
            ))
        }
        return results
    }
}

extension TypeCheckDriver {
    func checkIndependentBodies(files: [ASTFile], fileScopes: [Int32: FileScope], frontendJobs: Int) throws -> [DeclID: IndependentBodyResult] {
        guard frontendJobs > 1, files.count > 1, !sema.symbols.hasLazySymbolMaterialization else { return [:] }
        let work = files.compactMap { file -> IndependentFileInput? in
            guard let fileScope = fileScopes[file.fileID.rawValue] else { return nil }
            let declarations = file.topLevelDecls.compactMap { declaration -> (DeclID, FunDecl, SymbolID, [ExprID])? in
                guard !sema.unreachableTopLevelFunctionDecls.contains(declaration),
                      case let .funDecl(function)? = ast.arena.decl(declaration),
                      let symbol = sema.bindings.declSymbols[declaration],
                      let expressions = independentScalarExpressions(function, symbol: symbol)
                else { return nil }
                return (declaration, function, symbol, expressions)
            }
            return declarations.isEmpty ? nil : IndependentFileInput(file: file, scope: fileScope, declarations: declarations)
        }
        guard work.count > 1 else { return [:] }
        let inputs = IndependentBodyInputs(parent: self, files: work)
        let results = try SemaPerFileExecutor.collect(count: work.count, jobs: frontendJobs) { index in
            inputs.run(index)
        }
        return Dictionary(uniqueKeysWithValues: results.flatMap { $0 }.map { ($0.declaration, $0) })
    }

    func independentScalarExpressions(_ function: FunDecl, symbol: SymbolID) -> [ExprID]? {
        guard let words = encodeIndependentScalarExpressions(function, symbol: symbol),
              let result = LeanParser.runScan(IndependentScalarExpressionsInput(words: words)),
              result.valid == 1, result.eligible == 1
        else { return nil }
        var expressions: [ExprID] = []
        expressions.reserveCapacity(result.expressions.count)
        for rawValue in result.expressions {
            guard let id = Int32(exactly: rawValue), id >= 0 else { return nil }
            expressions.append(ExprID(rawValue: id))
        }
        return expressions
    }

    func isIndependentScalarType(_ type: TypeID) -> Bool {
        switch sema.types.kind(of: type) {
        case .primitive(_, .nonNull), .stringStruct(.nonNull): true
        default: false
        }
    }
}
