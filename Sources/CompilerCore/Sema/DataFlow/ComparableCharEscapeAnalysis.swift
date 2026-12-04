/// KUU-1211: escape analysis for `Comparable<Char>` locals, mirroring the part
/// of kotlinc's boxing elimination that is observable through `compareTo`.
///
/// On the JVM a local statically typed `Comparable<Char>` (nullable or not)
/// whose value provably comes from `Char` is stored as a primitive `char`, so
/// `value.compareTo(other)` lowers to `Intrinsics.compare` and yields the
/// normalized -1/0/1. Once the value can flow into an object-typed position the
/// local is boxed and the same call produces the raw code-unit difference.
///
/// Escape is storage-wide and propagates through plain copies
/// (`val d2 = d` / `d2 = d` between `Comparable<Char>` locals) in both
/// directions: if either end is boxed, both read boxed. Copies form an
/// undirected union-find; a component stays "unboxed" only when every member
/// has all-`Char` writes and no escaping read.
///
/// Reads verified against kotlinc bytecode as non-escaping (value may stay
/// primitive):
///   `v.compareTo(x)` / `v?.compareTo(x)` / `v!!.compareTo(x)` receivers,
///   `v == x` / `v != x` / `v < x` / `v <= x` / `v > x` / `v >= x` operands,
///   `v is T` / `v as T` subjects, `when (v)` subjects, dead statement reads,
///   the source side of a local-to-local copy.
/// Everything else escapes, notably `===`/`!==`, call arguments, `println(v)`,
/// other member receivers (`v.hashCode()`, `v.toString()`), string templates,
/// `in`/`!in`, `?:`, `v = x` with a non-`Char` right-hand side, and any read
/// inside a nested lambda / local function / object literal / local nominal
/// member body (capture = escape, verified: boxed on both sides).
///
/// Result is consumed by `tryLowerComparableCharCompareTo` in CallLowerer,
/// which swaps the `__kk_comparable_compareTo` (raw diff) dispatch of
/// `v.compareTo(other)` for `kk_char_compareTo` (normalized) when `v` is in
/// the returned set. Storage lowering is untouched — the local stays boxed —
/// `kk_char_compareTo` unboxes either representation.
final class ComparableCharEscapeAnalyzer {
    private struct UseSite {
        let use: ComparableCharUse
        let symbol: SymbolID
        let copyTarget: SymbolID?
    }

    private let ast: ASTModule
    private let symbols: SymbolTable
    private let types: TypeSystem
    private let bindings: BindingTable
    private let compareToName: InternedString

    private var candidates: Set<SymbolID> = []
    private var candidateDepth: [SymbolID: Int] = [:]
    private var uses: [UseSite] = []
    private var boxed: Set<SymbolID> = []
    private var unionParent: [SymbolID: SymbolID] = [:]
    private var candidateOrder: [SymbolID] = []
    private var copyEdges: [(source: SymbolID, target: SymbolID)] = []

    init(ast: ASTModule, symbols: SymbolTable, types: TypeSystem, bindings: BindingTable, interner: StringInterner) {
        self.ast = ast
        self.symbols = symbols
        self.types = types
        self.bindings = bindings
        self.compareToName = interner.intern("compareTo")
    }

    func analyze() -> Set<SymbolID> {
        for file in ast.sortedFiles {
            for declID in file.topLevelDecls {
                collectDecl(declID, depth: 0)
            }
        }
        guard !candidates.isEmpty else { return [] }
        for file in ast.sortedFiles {
            for declID in file.topLevelDecls {
                eachDeclChild(of: declID, depth: 1) { [self] exprID, depth, isStatement in
                    collectUses(exprID, depth: depth, statement: isStatement)
                }
            }
        }
        classifyUses()
        if let leanResult = unboxedComponentsWithLean() {
            return leanResult
        }
        return unboxedComponentsLegacy()
    }

    private func unboxedComponentsLegacy() -> Set<SymbolID> {
        var result: Set<SymbolID> = []
        for symbol in candidates where componentIsUnboxed(symbol) {
            result.insert(symbol)
        }
        return result
    }

    private func unboxedComponentsWithLean() -> Set<SymbolID>? {
        guard candidateOrder.count < 65536, copyEdges.count < 65536 else { return nil }
        var indexBySymbol: [SymbolID: Int] = [:]
        indexBySymbol.reserveCapacity(candidateOrder.count)
        for (index, symbol) in candidateOrder.enumerated() {
            indexBySymbol[symbol] = index
        }

        func appendUInt16(_ value: Int, to bytes: inout [UInt8]) {
            bytes.append(UInt8(value & 0xff))
            bytes.append(UInt8((value >> 8) & 0xff))
        }

        var bytes: [UInt8] = []
        bytes.reserveCapacity(copyEdges.count * 4 + boxed.count * 2)
        for edge in copyEdges {
            guard let sourceIndex = indexBySymbol[edge.source],
                  let targetIndex = indexBySymbol[edge.target]
            else { return nil }
            appendUInt16(sourceIndex, to: &bytes)
            appendUInt16(targetIndex, to: &bytes)
        }
        let badSymbols = boxed.sorted { $0.rawValue < $1.rawValue }
        guard badSymbols.count < 65536 else { return nil }
        var badIndices: [Int] = []
        for symbol in badSymbols {
            guard let index = indexBySymbol[symbol] else { continue }
            badIndices.append(index)
            appendUInt16(index, to: &bytes)
        }
        guard let indices = LeanParser.comparableCharComponents(
            bytes: bytes,
            candidateCount: candidateOrder.count,
            edgeCount: copyEdges.count,
            badCount: badIndices.count
        ) else { return nil }
        return Set(indices.map { candidateOrder[$0] })
    }

    private func isComparableCharType(_ type: TypeID?) -> Bool {
        guard let type,
              let comparableSymbol = types.comparableInterfaceSymbol,
              case let .classType(classType) = types.kind(of: type),
              classType.classSymbol == comparableSymbol,
              classType.args.count == 1,
              let argType = typeArgType(classType.args[0]),
              argType == types.charType
        else {
            return false
        }
        return true
    }

    private func typeArgType(_ arg: TypeArg) -> TypeID? {
        switch arg {
        case let .invariant(type), let .out(type), let .in(type):
            return type
        case .star:
            return nil
        }
    }

    private func isCharValue(_ exprID: ExprID) -> Bool {
        bindings.exprTypes[exprID] == types.charType
    }

    private func candidateRead(_ exprID: ExprID, allowNullAssert: Bool = false) -> SymbolID? {
        var current = exprID
        if allowNullAssert, case let .nullAssert(inner, _) = ast.arena.expr(current) {
            current = inner
        }
        guard case .nameRef = ast.arena.expr(current),
              let symbol = bindings.identifierSymbols[current],
              candidates.contains(symbol)
        else {
            return nil
        }
        return symbol
    }

    private func unionFind(_ symbol: SymbolID) -> SymbolID {
        var current = symbol
        while let parent = unionParent[current], parent != current {
            current = parent
        }
        return current
    }

    private func unionCopy(_ lhs: SymbolID, _ rhs: SymbolID) {
        unionParent[unionFind(rhs)] = unionFind(lhs)
    }

    private func recordCopy(source: SymbolID, target: SymbolID) {
        copyEdges.append((source: source, target: target))
    }

    private func componentIsUnboxed(_ symbol: SymbolID) -> Bool {
        let root = unionFind(symbol)
        return !boxed.contains { unionFind($0) == root }
    }

    private func eachChildExpr(
        of exprID: ExprID,
        depth: Int,
        _ visit: @escaping (ExprID, Int, Bool) -> Void
    ) {
        guard let expr = ast.arena.expr(exprID) else {
            return
        }
        let eachBody: (FunctionBody, Int) -> Void = { body, bodyDepth in
            switch body {
            case let .block(exprs, _):
                for e in exprs { visit(e, bodyDepth, true) }
            case let .expr(e, _):
                visit(e, bodyDepth, false)
            case .unit:
                break
            }
        }
        switch expr {
        case let .localDecl(_, _, _, initializer, _, _, _):
            if let initializer { visit(initializer, depth, false) }
        case let .localAssign(_, value, _):
            visit(value, depth, false)
        case let .memberAssign(receiver, _, value, _),
             let .safeMemberAssign(receiver, _, value, _):
            visit(receiver, depth, false)
            visit(value, depth, false)
        case let .indexedAssign(receiver, indices, value, _):
            visit(receiver, depth, false)
            for index in indices { visit(index, depth, false) }
            visit(value, depth, false)
        case let .call(callee, _, args, _):
            visit(callee, depth, false)
            for arg in args { visit(arg.expr, depth, false) }
        case let .memberCall(receiver, _, _, args, _),
             let .safeMemberCall(receiver, _, _, args, _):
            visit(receiver, depth, false)
            for arg in args { visit(arg.expr, depth, false) }
        case let .indexedAccess(receiver, indices, _):
            visit(receiver, depth, false)
            for index in indices { visit(index, depth, false) }
        case let .binary(_, lhs, rhs, _):
            visit(lhs, depth, false)
            visit(rhs, depth, false)
        case let .whenExpr(subject, branches, elseExpr, _):
            if let subject { visit(subject, depth, false) }
            for branch in branches {
                for condition in branch.conditions { visit(condition, depth, false) }
                if let guardExpr = branch.guard_ { visit(guardExpr, depth, false) }
                visit(branch.body, depth, false)
            }
            if let elseExpr { visit(elseExpr, depth, false) }
        case let .returnExpr(value, _, _):
            if let value { visit(value, depth, false) }
        case let .ifExpr(condition, thenExpr, elseExpr, _):
            visit(condition, depth, false)
            visit(thenExpr, depth, false)
            if let elseExpr { visit(elseExpr, depth, false) }
        case let .tryExpr(body, catchClauses, finallyExpr, _):
            visit(body, depth, false)
            for clause in catchClauses { visit(clause.body, depth, false) }
            if let finallyExpr { visit(finallyExpr, depth, false) }
        case let .unaryExpr(_, operand, _):
            visit(operand, depth, false)
        case let .isCheck(subject, _, _, _), let .asCast(subject, _, _, _):
            visit(subject, depth, false)
        case let .nullAssert(inner, _):
            visit(inner, depth, false)
        case let .compoundAssign(_, _, value, _):
            visit(value, depth, false)
        case let .indexedCompoundAssign(_, receiver, indices, value, _):
            visit(receiver, depth, false)
            for index in indices { visit(index, depth, false) }
            visit(value, depth, false)
        case let .memberCompoundAssign(_, receiver, _, value, _):
            visit(receiver, depth, false)
            visit(value, depth, false)
        case let .throwExpr(value, _):
            visit(value, depth, false)
        case let .lambdaLiteral(_, body, _, _):
            visit(body, depth + 1, false)
        case let .localFunDecl(_, _, valueParams, _, body, _, _, _, _):
            for param in valueParams {
                if let defaultValue = param.defaultValue { visit(defaultValue, depth + 1, false) }
            }
            eachBody(body, depth + 1)
        case let .callableRef(receiver, _, _):
            if let receiver { visit(receiver, depth, false) }
        case let .blockExpr(statements, trailingExpr, _):
            for statement in statements { visit(statement, depth, true) }
            if let trailingExpr { visit(trailingExpr, depth, false) }
        case let .stringTemplate(parts, _):
            for part in parts {
                if case let .expression(partExpr) = part { visit(partExpr, depth, false) }
            }
        case let .inExpr(lhs, rhs, _), let .notInExpr(lhs, rhs, _):
            visit(lhs, depth, false)
            visit(rhs, depth, false)
        case let .destructuringDecl(_, _, initializer, _):
            visit(initializer, depth, false)
        case let .forExpr(_, iterable, body, _, _):
            visit(iterable, depth, false)
            visit(body, depth, false)
        case let .forDestructuringExpr(_, iterable, body, _, _):
            visit(iterable, depth, false)
            visit(body, depth, false)
        case let .whileExpr(condition, body, _, _):
            visit(condition, depth, false)
            visit(body, depth, false)
        case let .doWhileExpr(body, condition, _, _):
            visit(body, depth, false)
            visit(condition, depth, false)
        case let .objectLiteral(_, declID, _):
            guard let declID, let decl = ast.arena.decl(declID),
                  case let .objectDecl(objectDecl) = decl
            else { break }
            for arg in objectDecl.superTypeConstructorArgs {
                visit(arg.expr, depth, false)
            }
            for entry in objectDecl.superTypeEntries {
                if let delegateExpression = entry.delegateExpression {
                    visit(delegateExpression, depth, false)
                }
                for arg in entry.constructorArgs {
                    visit(arg.expr, depth, false)
                }
            }
            for initBlock in objectDecl.initBlocks {
                eachBody(initBlock, depth + 1)
            }
            for member in objectDecl.memberFunctions + objectDecl.memberProperties {
                eachDeclChild(of: member, depth: depth + 1, visit)
            }
            eachNestedNominal(of: objectDecl, depth: depth + 1, visit)
        case let .localNominalDecl(declID, _):
            eachDeclChild(of: declID, depth: depth + 1, visit)
        case .nullLiteral, .intLiteral, .longLiteral, .uintLiteral, .ulongLiteral, .floatLiteral,
             .doubleLiteral, .charLiteral, .boolLiteral, .stringLiteral, .nameRef,
             .breakExpr, .continueExpr, .superRef, .thisRef:
            break
        }
    }

    private func eachDeclChild(of declID: DeclID, depth: Int, _ visit: @escaping (ExprID, Int, Bool) -> Void) {
        guard let decl = ast.arena.decl(declID) else {
            return
        }
        let eachBody: (FunctionBody) -> Void = { body in
            switch body {
            case let .block(exprs, _):
                for e in exprs { visit(e, depth, true) }
            case let .expr(e, _):
                visit(e, depth, false)
            case .unit:
                break
            }
        }
        let eachProperty: (PropertyDecl) -> Void = { property in
            if let initializer = property.initializer { visit(initializer, depth, false) }
            if let delegateExpression = property.delegateExpression { visit(delegateExpression, depth, false) }
            if let initializer = property.explicitBackingField?.initializer { visit(initializer, depth, false) }
            if let getter = property.getter { eachBody(getter.body) }
            if let setter = property.setter { eachBody(setter.body) }
            if let delegateBody = property.delegateBody { eachBody(delegateBody) }
        }
        let eachFun: (FunDecl) -> Void = { fun in
            for param in fun.valueParams {
                if let defaultValue = param.defaultValue { visit(defaultValue, depth, false) }
            }
            eachBody(fun.body)
        }
        let eachCtor: (ConstructorDecl) -> Void = { ctor in
            for param in ctor.valueParams {
                if let defaultValue = param.defaultValue { visit(defaultValue, depth, false) }
            }
            if let delegationCall = ctor.delegationCall {
                for arg in delegationCall.args { visit(arg.expr, depth, false) }
            }
            eachBody(ctor.body)
        }
        switch decl {
        case let .funDecl(fun):
            eachFun(fun)
        case let .propertyDecl(property):
            eachProperty(property)
        case let .classDecl(classDecl):
            for param in classDecl.primaryConstructorParams {
                if let defaultValue = param.defaultValue { visit(defaultValue, depth, false) }
            }
            for entry in classDecl.superTypeEntries {
                if let delegateExpression = entry.delegateExpression { visit(delegateExpression, depth, false) }
                for arg in entry.constructorArgs { visit(arg.expr, depth, false) }
            }
            for initBlock in classDecl.initBlocks { eachBody(initBlock) }
            for ctor in classDecl.secondaryConstructors { eachCtor(ctor) }
            for entry in classDecl.enumEntries {
                for arg in entry.constructorArgs { visit(arg.expr, depth, false) }
                for initBlock in entry.initBlocks { eachBody(initBlock) }
                for member in entry.memberFunctions + entry.memberProperties + entry.nestedClasses {
                    eachDeclChild(of: member, depth: depth, visit)
                }
            }
            eachNestedNominal(
                memberFunctions: classDecl.memberFunctions,
                memberProperties: classDecl.memberProperties,
                nestedClasses: classDecl.nestedClasses,
                nestedObjects: classDecl.nestedObjects,
                companion: classDecl.companionObject,
                depth: depth,
                visit
            )
        case let .objectDecl(objectDecl):
            for arg in objectDecl.superTypeConstructorArgs { visit(arg.expr, depth, false) }
            for entry in objectDecl.superTypeEntries {
                if let delegateExpression = entry.delegateExpression { visit(delegateExpression, depth, false) }
                for arg in entry.constructorArgs { visit(arg.expr, depth, false) }
            }
            for initBlock in objectDecl.initBlocks { eachBody(initBlock) }
            eachNestedNominal(
                memberFunctions: objectDecl.memberFunctions,
                memberProperties: objectDecl.memberProperties,
                nestedClasses: objectDecl.nestedClasses,
                nestedObjects: objectDecl.nestedObjects,
                companion: nil,
                depth: depth,
                visit
            )
        case let .interfaceDecl(interfaceDecl):
            eachNestedNominal(
                memberFunctions: interfaceDecl.memberFunctions,
                memberProperties: interfaceDecl.memberProperties,
                nestedClasses: interfaceDecl.nestedClasses,
                nestedObjects: interfaceDecl.nestedObjects,
                companion: interfaceDecl.companionObject,
                depth: depth,
                visit
            )
        case let .enumEntryDecl(entry):
            for arg in entry.constructorArgs { visit(arg.expr, depth, false) }
            for member in entry.memberFunctions + entry.memberProperties + entry.nestedClasses {
                eachDeclChild(of: member, depth: depth, visit)
            }
        case .typeAliasDecl:
            break
        }
    }

    private func eachNestedNominal(
        memberFunctions: [DeclID],
        memberProperties: [DeclID],
        nestedClasses: [DeclID],
        nestedObjects: [DeclID],
        companion: DeclID?,
        depth: Int,
        _ visit: @escaping (ExprID, Int, Bool) -> Void
    ) {
        for member in memberFunctions + memberProperties {
            eachDeclChild(of: member, depth: depth, visit)
        }
        for nested in nestedClasses + nestedObjects {
            eachDeclChild(of: nested, depth: depth, visit)
        }
        if let companion {
            eachDeclChild(of: companion, depth: depth, visit)
        }
    }

    private func eachNestedNominal(of objectDecl: ObjectDecl, depth: Int, _ visit: @escaping (ExprID, Int, Bool) -> Void) {
        eachNestedNominal(
            memberFunctions: [],
            memberProperties: [],
            nestedClasses: objectDecl.nestedClasses,
            nestedObjects: objectDecl.nestedObjects,
            companion: nil,
            depth: depth,
            visit
        )
    }

    private func collectDecl(_ declID: DeclID, depth: Int) {
        eachDeclChild(of: declID, depth: depth + 1) { [self] exprID, exprDepth, _ in
            collectExpr(exprID, depth: exprDepth)
        }
    }

    private func collectExpr(_ exprID: ExprID, depth: Int) {
        if case let .localDecl(_, _, _, _, isDelegated, _, _) = ast.arena.expr(exprID),
           !isDelegated,
           let symbol = bindings.identifierSymbols[exprID],
           isComparableCharType(symbols.propertyType(for: symbol) ?? bindings.exprTypes[exprID])
        {
            if candidates.insert(symbol).inserted {
                candidateOrder.append(symbol)
            }
            candidateDepth[symbol] = depth
        }
        eachChildExpr(of: exprID, depth: depth) { [self] child, childDepth, _ in
            collectExpr(child, depth: childDepth)
        }
    }

    private func classifyUses() {
        let facts = uses.map(\.use)
        let decisions = LeanParser.classifyComparableCharUses(facts) ?? facts.map(\.legacyDecision)
        for (site, decision) in zip(uses, decisions) {
            switch decision {
            case .ignore:
                break
            case .box:
                boxed.insert(site.symbol)
            case .copy:
                guard let target = site.copyTarget else {
                    boxed.insert(site.symbol)
                    continue
                }
                recordCopy(source: site.symbol, target: target)
                unionCopy(target, site.symbol)
            }
        }
    }

    private func collectRead(
        _ symbol: SymbolID,
        kind: ComparableCharUseKind,
        depth: Int,
        flags: ComparableCharUseFlags = [],
        copyTarget: SymbolID? = nil
    ) {
        var flags = flags
        if copyTarget != nil { flags.insert(.candidateTarget) }
        let use = ComparableCharUse(
            kind: kind,
            flags: flags,
            depth: UInt64(depth),
            declarationDepth: UInt64(candidateDepth[symbol]!)
        )
        uses.append(UseSite(use: use, symbol: symbol, copyTarget: copyTarget))
    }

    private func collectOperand(
        _ exprID: ExprID,
        kind: ComparableCharUseKind,
        depth: Int,
        flags: ComparableCharUseFlags = []
    ) {
        if let symbol = candidateRead(exprID, allowNullAssert: kind == .memberReceiver) {
            collectRead(symbol, kind: kind, depth: depth, flags: flags)
        } else {
            collectUses(exprID, depth: depth, statement: false)
        }
    }

    private func collectWrite(target exprID: ExprID, value: ExprID, depth: Int) {
        let target = bindings.identifierSymbols[exprID].flatMap { candidates.contains($0) ? $0 : nil }
        if let source = candidateRead(value) {
            collectRead(source, kind: .copySource, depth: depth, copyTarget: target)
            return
        }
        if let target {
            let flags: ComparableCharUseFlags = isCharValue(value) ? .charValue : []
            uses.append(UseSite(
                use: ComparableCharUse(kind: .assignmentValue, flags: flags), symbol: target, copyTarget: nil
            ))
        }
        collectUses(value, depth: depth, statement: false)
    }

    private func collectUses(_ exprID: ExprID, depth: Int, statement: Bool) {
        guard let expr = ast.arena.expr(exprID) else {
            return
        }
        switch expr {
        case .nameRef:
            if let symbol = candidateRead(exprID) {
                collectRead(symbol, kind: statement ? .statement : .value, depth: depth)
            }

        case let .localDecl(_, _, _, initializer, isDelegated, _, _):
            if let initializer {
                if isDelegated {
                    collectUses(initializer, depth: depth, statement: false)
                } else {
                    collectWrite(target: exprID, value: initializer, depth: depth)
                }
            }

        case let .localAssign(_, value, _):
            collectWrite(target: exprID, value: value, depth: depth)

        case let .compoundAssign(_, _, value, _):
            if let symbol = bindings.identifierSymbols[exprID], candidates.contains(symbol) {
                uses.append(UseSite(
                    use: ComparableCharUse(kind: .compoundAssignment), symbol: symbol, copyTarget: nil
                ))
            }
            collectUses(value, depth: depth, statement: false)

        case let .memberCall(receiver, callee, _, args, _),
             let .safeMemberCall(receiver, callee, _, args, _):
            var flags: ComparableCharUseFlags = []
            if callee == compareToName { flags.insert(.namedCompareTo) }
            if args.count == 1 { flags.insert(.singleArgument) }
            collectOperand(receiver, kind: .memberReceiver, depth: depth, flags: flags)
            for arg in args {
                collectUses(arg.expr, depth: depth, statement: false)
            }

        case let .binary(op, lhs, rhs, _):
            let kind = ComparableCharUseKind(binaryOp: op)
            collectOperand(lhs, kind: kind, depth: depth)
            collectOperand(rhs, kind: kind, depth: depth)

        case let .isCheck(subject, _, _, _), let .asCast(subject, _, _, _):
            collectOperand(subject, kind: .typeSubject, depth: depth)

        case let .whenExpr(subject, branches, elseExpr, _):
            if let subject {
                collectOperand(subject, kind: .whenSubject, depth: depth)
            }
            for branch in branches {
                for condition in branch.conditions {
                    collectUses(condition, depth: depth, statement: false)
                }
                if let guardExpr = branch.guard_ {
                    collectUses(guardExpr, depth: depth, statement: false)
                }
                collectUses(branch.body, depth: depth, statement: false)
            }
            if let elseExpr {
                collectUses(elseExpr, depth: depth, statement: false)
            }

        default:
            eachChildExpr(of: exprID, depth: depth) { [self] child, childDepth, isStatement in
                collectUses(child, depth: childDepth, statement: isStatement)
            }
        }
    }
}
