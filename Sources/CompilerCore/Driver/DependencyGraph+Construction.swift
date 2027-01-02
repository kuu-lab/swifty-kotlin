extension DependencyGraph {
    static func build(from ctx: CompilationContext) -> DependencyGraph {
        let graph = DependencyGraph()
        guard let sema = ctx.sema, let ast = ctx.ast else {
            return graph
        }
        let interner = ctx.interner
        var symbolsByFile: [FileID: Set<String>] = [:]
        for sym in sema.symbols.allSymbols() {
            guard let symFileID = sema.symbols.sourceFileID(for: sym.id) else { continue }
            symbolsByFile[symFileID, default: []].insert(interner.resolve(sym.name))
        }

        var providedByFile: [FileID: Set<String>] = [:]
        for file in ast.files {
            var names = symbolsByFile[file.fileID] ?? []
            for id in file.topLevelDecls {
                if let decl = ast.arena.decl(id) {
                    names.insert(interner.resolve(decl.name))
                }
            }
            providedByFile[file.fileID] = names
        }
        let allProvidedSymbols = providedByFile.values.reduce(into: Set<String>()) { result, symbols in
            result.formUnion(symbols)
        }

        for file in ast.files {
            let filePath = ctx.sourceManager.path(of: file.fileID)
            guard !filePath.isEmpty, let provided = providedByFile[file.fileID] else { continue }
            let package = file.packageFQName.map(interner.resolve).joined(separator: ".")
            var collector = DependencyCollector(
                ast: ast, interner: interner, availableSymbols: allProvidedSymbols
            )
            let depended = collector.collect(file: file)
            graph.recordProvided(filePath: filePath, symbols: provided, package: package)
            graph.recordDepended(filePath: filePath, symbols: depended)
            for imp in file.imports where imp.isWildcard {
                let importedPackage = imp.path.map(interner.resolve).joined(separator: ".")
                graph.recordWildcardImport(filePath: filePath, package: importedPackage)
            }
        }
        return graph
    }

    private struct DependencyCollector {
        let ast: ASTModule
        let interner: StringInterner
        let availableSymbols: Set<String>
        private var depended: Set<String> = []

        init(ast: ASTModule, interner: StringInterner, availableSymbols: Set<String>) {
            self.ast = ast
            self.interner = interner
            self.availableSymbols = availableSymbols
        }

        mutating func collect(file: ASTFile) -> Set<String> {
            for imp in file.imports {
                if imp.isWildcard {
                    continue
                }
                if let alias = imp.alias {
                    depended.insert(interner.resolve(alias))
                } else if let last = imp.path.last {
                    let name = interner.resolve(last)
                    if name != "*" {
                        depended.insert(name)
                    }
                }
            }
            for declID in file.topLevelDecls {
                collectDecl(declID)
            }
            for exprID in file.scriptBody {
                collectExpr(exprID)
            }
            return depended
        }

        private mutating func collectDecl(_ declID: DeclID) {
            guard let decl = ast.arena.decl(declID) else { return }

            switch decl {
            case let .classDecl(d):
                collectTypeParams(d.typeParams)
                collectParams(d.primaryConstructorParams)
                decl.forEachNominalMember { collectDecl($0) }
                for entry in d.superTypeEntries {
                    collectTypeRef(entry.typeRef)
                    if let delegateExpression = entry.delegateExpression {
                        collectExpr(delegateExpression)
                    }
                    collectCallArgs(entry.constructorArgs)
                }
                for initBlock in d.initBlocks {
                    collectBody(initBlock)
                }
                for constructor in d.secondaryConstructors {
                    collectParams(constructor.valueParams)
                    if let delegationCall = constructor.delegationCall {
                        collectCallArgs(delegationCall.args)
                    }
                    collectBody(constructor.body)
                }
                for typeAlias in d.nestedTypeAliases {
                    collectTypeAlias(typeAlias)
                }
                for entry in d.enumEntries {
                    collectCallArgs(entry.constructorArgs)
                    for initBlock in entry.initBlocks {
                        collectBody(initBlock)
                    }
                    for memberID in entry.memberFunctions + entry.memberProperties + entry.nestedClasses {
                        collectDecl(memberID)
                    }
                }
            case let .interfaceDecl(d):
                collectTypeParams(d.typeParams)
                decl.forEachNominalMember { collectDecl($0) }
                collectTypeRefs(d.superTypes)
                for typeAlias in d.nestedTypeAliases {
                    collectTypeAlias(typeAlias)
                }
            case let .objectDecl(d):
                decl.forEachNominalMember { collectDecl($0) }
                collectTypeRefs(d.superTypes)
                collectCallArgs(d.superTypeConstructorArgs)
                for initBlock in d.initBlocks {
                    collectBody(initBlock)
                }
                for typeAlias in d.nestedTypeAliases {
                    collectTypeAlias(typeAlias)
                }
            case let .funDecl(d):
                collectFunDecl(d)
            case let .propertyDecl(d):
                if let typeRef = d.type {
                    collectTypeRef(typeRef)
                }
                if let receiverType = d.receiverType {
                    collectTypeRef(receiverType)
                }
                if let initializer = d.initializer {
                    collectExpr(initializer)
                }
                if let delegateExpression = d.delegateExpression {
                    collectExpr(delegateExpression)
                }
                if let delegateBody = d.delegateBody {
                    collectBody(delegateBody)
                }
                if let getter = d.getter {
                    collectBody(getter.body)
                }
                if let setter = d.setter {
                    collectBody(setter.body)
                }
                if let backingField = d.explicitBackingField {
                    if let typeRef = backingField.type {
                        collectTypeRef(typeRef)
                    }
                    if let initializer = backingField.initializer {
                        collectExpr(initializer)
                    }
                }
            case let .typeAliasDecl(d):
                collectTypeAlias(d)
            case let .enumEntryDecl(d):
                collectCallArgs(d.constructorArgs)
                for memberID in d.memberFunctions {
                    collectDecl(memberID)
                }
            }
        }

        private mutating func collectFunDecl(_ d: FunDecl) {
            collectTypeParams(d.typeParams)
            if let receiverType = d.receiverType {
                collectTypeRef(receiverType)
            }
            collectParams(d.valueParams)
            if let retType = d.returnType {
                collectTypeRef(retType)
            }
            collectBody(d.body)
        }

        private mutating func collectTypeParams(_ params: [TypeParamDecl]) {
            for param in params {
                for upperBound in param.upperBounds {
                    collectTypeRef(upperBound)
                }
            }
        }

        private mutating func collectParams(_ params: [ValueParamDecl]) {
            for param in params {
                if let typeRef = param.type {
                    collectTypeRef(typeRef)
                }
                if let defaultValue = param.defaultValue {
                    collectExpr(defaultValue)
                }
            }
        }

        private mutating func collectTypeAlias(_ d: TypeAliasDecl) {
            collectTypeParams(d.typeParams)
            if let underlyingType = d.underlyingType {
                collectTypeRef(underlyingType)
            }
        }

        private mutating func collectBody(_ body: FunctionBody) {
            switch body {
            case let .block(expressions, _):
                for expression in expressions {
                    collectExpr(expression)
                }
            case let .expr(expression, _):
                collectExpr(expression)
            case .unit:
                break
            }
        }

        private mutating func collectCallArgs(_ arguments: [CallArgument]) {
            for argument in arguments {
                collectExpr(argument.expr)
            }
        }

        private mutating func collectBinaryExpr(_ exprID: ExprID) {
            var leftmost = exprID
            var rightOperands: [ExprID] = []
            spine: while let expr = ast.arena.expr(leftmost) {
                switch expr {
                case let .binary(_, lhs, rhs, _), let .inExpr(lhs, rhs, _), let .notInExpr(lhs, rhs, _):
                    rightOperands.append(rhs)
                    leftmost = lhs
                default:
                    break spine
                }
            }
            collectExpr(leftmost)
            for operand in rightOperands.reversed() {
                collectExpr(operand)
            }
        }

        private mutating func collectExpr(_ exprID: ExprID) {
            guard let expr = ast.arena.expr(exprID) else { return }

            switch expr {
            case .nullLiteral, .intLiteral, .longLiteral, .uintLiteral, .ulongLiteral,
                 .floatLiteral, .doubleLiteral, .charLiteral, .boolLiteral,
                 .stringLiteral, .breakExpr, .continueExpr, .thisRef:
                break
            case let .stringTemplate(parts, _):
                for part in parts {
                    if case let .expression(expression) = part {
                        collectExpr(expression)
                    }
                }
            case let .nameRef(name, _):
                collectName(name)
            case let .forExpr(_, iterable, body, _, _), let .forDestructuringExpr(_, iterable, body, _, _):
                collectExpr(iterable)
                collectExpr(body)
            case let .whileExpr(condition, body, _, _), let .doWhileExpr(body, condition, _, _):
                collectExpr(condition)
                collectExpr(body)
            case let .localDecl(_, _, typeAnnotation, initializer, _, _, _):
                if let typeAnnotation {
                    collectTypeRef(typeAnnotation)
                }
                if let initializer {
                    collectExpr(initializer)
                }
            case let .localAssign(_, value, _), let .throwExpr(value, _), let .returnExpr(value: value?, _, _):
                collectExpr(value)
            case .returnExpr(value: nil, _, _):
                break
            case let .memberAssign(receiver, callee, value, _),
                 let .safeMemberAssign(receiver, callee, value, _):
                collectName(callee)
                collectExpr(receiver)
                collectExpr(value)
            case let .indexedAssign(receiver, indices, value, _):
                collectExpr(receiver)
                for index in indices {
                    collectExpr(index)
                }
                collectExpr(value)
            case let .call(callee, typeArgs, args, _):
                collectTypeRefs(typeArgs)
                collectExpr(callee)
                collectCallArgs(args)
            case let .memberCall(receiver, callee, typeArgs, args, _), let .safeMemberCall(receiver, callee, typeArgs, args, _):
                collectName(callee)
                collectTypeRefs(typeArgs)
                collectExpr(receiver)
                collectCallArgs(args)
            case let .indexedAccess(receiver, indices, _):
                collectExpr(receiver)
                for index in indices {
                    collectExpr(index)
                }
            case .binary, .inExpr, .notInExpr:
                collectBinaryExpr(exprID)
            case let .whenExpr(subject, branches, elseExpr, _):
                if let subject {
                    collectExpr(subject)
                }
                for branch in branches {
                    for condition in branch.conditions {
                        collectExpr(condition)
                    }
                    if let guardExpr = branch.guard_ {
                        collectExpr(guardExpr)
                    }
                    collectExpr(branch.body)
                }
                if let elseExpr {
                    collectExpr(elseExpr)
                }
            case let .ifExpr(condition, thenExpr, elseExpr, _):
                collectExpr(condition)
                collectExpr(thenExpr)
                if let elseExpr {
                    collectExpr(elseExpr)
                }
            case let .tryExpr(body, catchClauses, finallyExpr, _):
                collectExpr(body)
                for clause in catchClauses {
                    collectExpr(clause.body)
                    if let paramType = clause.paramType {
                        collectTypeRef(paramType)
                    }
                }
                if let finallyExpr {
                    collectExpr(finallyExpr)
                }
            case let .unaryExpr(_, operand, _), let .nullAssert(operand, _):
                collectExpr(operand)
            case let .isCheck(expression, type, _, _), let .asCast(expression, type, _, _):
                collectExpr(expression)
                collectTypeRef(type)
            case let .compoundAssign(_, _, value, _):
                collectExpr(value)
            case let .indexedCompoundAssign(_, receiver, indices, value, _):
                collectExpr(receiver)
                for index in indices {
                    collectExpr(index)
                }
                collectExpr(value)
            case let .memberCompoundAssign(_, receiver, callee, value, _):
                collectName(callee)
                collectExpr(receiver)
                collectExpr(value)
            case let .lambdaLiteral(_, body, _, _):
                collectExpr(body)
            case let .objectLiteral(superTypes, decl, _):
                for superType in superTypes {
                    collectTypeRef(superType)
                }
                if let decl {
                    collectDecl(decl)
                }
            case let .callableRef(receiver, member, _):
                collectName(member)
                if let receiver {
                    collectExpr(receiver)
                }
            case let .localFunDecl(_, receiverType, valueParams, returnType, body, _, _, typeParams, _):
                if let receiverType {
                    collectTypeRef(receiverType)
                }
                collectTypeParams(typeParams)
                collectParams(valueParams)
                if let returnType {
                    collectTypeRef(returnType)
                }
                collectBody(body)
            case let .localNominalDecl(declID, _):
                collectDecl(declID)
            case let .blockExpr(statements, trailingExpr, _):
                for statement in statements {
                    collectExpr(statement)
                }
                if let trailingExpr {
                    collectExpr(trailingExpr)
                }
            case let .superRef(interfaceQualifier, label, _):
                if let interfaceQualifier {
                    collectName(interfaceQualifier)
                }
                if let label {
                    collectName(label)
                }
            case let .destructuringDecl(_, _, initializer, _):
                collectExpr(initializer)
            }
        }

        private mutating func collectTypeRef(_ typeRefID: TypeRefID) {
            guard let typeRef = ast.arena.typeRef(typeRefID) else { return }

            switch typeRef {
            case .named, .qualifiedNamed:
                guard let namedType = typeRef.namedType else { return }
                // Use only the last path component (the simple type name) to match
                // provided symbol granularity. Earlier components are package/module
                // qualifiers that don't correspond to per-file provided symbols.
                if let last = namedType.path.last {
                    depended.insert(interner.resolve(last))
                }
                for arg in namedType.args {
                    switch arg {
                    case let .invariant(typeRef), let .out(typeRef), let .in(typeRef):
                        collectTypeRef(typeRef)
                    case .star:
                        break
                    }
                }
            case let .functionType(contextReceiverTypes, receiverType, paramTypes, returnType, _, _):
                for contextReceiverType in contextReceiverTypes {
                    collectTypeRef(contextReceiverType)
                }
                if let receiverType {
                    collectTypeRef(receiverType)
                }
                for paramType in paramTypes {
                    collectTypeRef(paramType)
                }
                collectTypeRef(returnType)
            case let .intersection(parts):
                for part in parts {
                    collectTypeRef(part)
                }
            case let .annotated(base, annotations):
                for annotation in annotations {
                    depended.insert(annotation.name.split(separator: ".").last.map(String.init) ?? annotation.name)
                }
                collectTypeRef(base)
            }
        }

        private mutating func collectName(_ name: InternedString) {
            let resolved = interner.resolve(name)
            if availableSymbols.contains(resolved) {
                depended.insert(resolved)
            }
        }

        private mutating func collectTypeRefs(_ typeArgs: [TypeRefID]) {
            for typeArg in typeArgs {
                collectTypeRef(typeArg)
            }
        }
    }
}
