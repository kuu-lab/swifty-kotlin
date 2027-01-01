import Foundation

public struct ASTArenaSnapshot: Codable {
    public fileprivate(set) var declarations: [Decl]
    public fileprivate(set) var expressions: [Expr]
    public fileprivate(set) var typeRefs: [TypeRef]
    public fileprivate(set) var loopLabels: [ExprID: InternedString]
    public fileprivate(set) var whenSubjectVarNames: [ExprID: InternedString]
    public fileprivate(set) var whenSubjectTypeRefs: [ExprID: TypeRefID]
    public fileprivate(set) var forVariableTypeRefs: [ExprID: TypeRefID]
    public fileprivate(set) var lambdaParamTypeRefs: [ExprID: [TypeRefID?]]
    public fileprivate(set) var callableRefReceiverTypeRefs: [ExprID: TypeRefID]
    public fileprivate(set) var infixCallExpressions: Set<ExprID>
    public fileprivate(set) var infixFunctionExpressions: Set<ExprID>
    public fileprivate(set) var operatorFunctionExpressions: Set<ExprID>
    public fileprivate(set) var explicitCallExpressions: Set<ExprID>
    public fileprivate(set) var receiverExpressionArgsCallExpressions: Set<ExprID>
    public fileprivate(set) var typeQualifierCallExpressions: Set<ExprID>
    public fileprivate(set) var incrementDecrementExpressions: Set<ExprID>
    public fileprivate(set) var incrementDecrementValueExpressions: Set<ExprID>
    public fileprivate(set) var callResultCompoundAssignmentBlocks: Set<ExprID>
    public fileprivate(set) var nullAssertedCompoundAssignReads: Set<ExprID>
    /// Tracks lambda literals whose leading `label@` is bound to a following
    /// postfix expression. In Kotlin a label prefixes the whole postfix-unary
    /// expression, so `foo@{ ... }()` labels the invocation rather than the
    /// lambda — `return@foo` inside then targets a label that does not denote
    /// a function and must be rejected.
    public fileprivate(set) var nonFunctionLambdaLabels: Set<ExprID>
    public fileprivate(set) var incrementDecrementCachedValues: [ExprID: ExprID]
    public fileprivate(set) var expressionAnnotations: [ExprID: [AnnotationNode]]
    public fileprivate(set) var anonymousFunctionExpressions: Set<ExprID>
    public fileprivate(set) var labeledAnonymousFunctionExpressions: Set<ExprID>
    public fileprivate(set) var parenthesizedExpressions: Set<ExprID>
    public fileprivate(set) var localFunContextReceivers: [ExprID: [ContextReceiverDecl]]
    public fileprivate(set) var localInlineFunctionExpressions: Set<ExprID>
    public fileprivate(set) var localBodilessExemptFunctionExpressions: Set<ExprID>
    public fileprivate(set) var localAbstractFunctionExpressions: Set<ExprID>
    public fileprivate(set) var destructuringDeclLayouts: [ExprID: DestructuringDeclLayout]

    public init(
        declarations: [Decl],
        expressions: [Expr],
        typeRefs: [TypeRef],
        loopLabels: [ExprID: InternedString],
        whenSubjectVarNames: [ExprID: InternedString],
        whenSubjectTypeRefs: [ExprID: TypeRefID] = [:],
        forVariableTypeRefs: [ExprID: TypeRefID] = [:],
        lambdaParamTypeRefs: [ExprID: [TypeRefID?]] = [:],
        callableRefReceiverTypeRefs: [ExprID: TypeRefID] = [:],
        infixCallExpressions: Set<ExprID> = [],
        infixFunctionExpressions: Set<ExprID> = [],
        operatorFunctionExpressions: Set<ExprID> = [],
        explicitCallExpressions: Set<ExprID> = [],
        receiverExpressionArgsCallExpressions: Set<ExprID> = [],
        typeQualifierCallExpressions: Set<ExprID> = [],
        incrementDecrementExpressions: Set<ExprID> = [],
        incrementDecrementValueExpressions: Set<ExprID> = [],
        callResultCompoundAssignmentBlocks: Set<ExprID> = [],
        nullAssertedCompoundAssignReads: Set<ExprID> = [],
        nonFunctionLambdaLabels: Set<ExprID> = [],
        incrementDecrementCachedValues: [ExprID: ExprID] = [:],
        expressionAnnotations: [ExprID: [AnnotationNode]] = [:],
        anonymousFunctionExpressions: Set<ExprID> = [],
        labeledAnonymousFunctionExpressions: Set<ExprID> = [],
        parenthesizedExpressions: Set<ExprID> = [],
        localFunContextReceivers: [ExprID: [ContextReceiverDecl]] = [:],
        localInlineFunctionExpressions: Set<ExprID> = [],
        localBodilessExemptFunctionExpressions: Set<ExprID> = [],
        localAbstractFunctionExpressions: Set<ExprID> = [],
        destructuringDeclLayouts: [ExprID: DestructuringDeclLayout] = [:]
    ) {
        self.declarations = declarations
        self.expressions = expressions
        self.typeRefs = typeRefs
        self.loopLabels = loopLabels
        self.whenSubjectVarNames = whenSubjectVarNames
        self.whenSubjectTypeRefs = whenSubjectTypeRefs
        self.forVariableTypeRefs = forVariableTypeRefs
        self.lambdaParamTypeRefs = lambdaParamTypeRefs
        self.callableRefReceiverTypeRefs = callableRefReceiverTypeRefs
        self.infixCallExpressions = infixCallExpressions
        self.infixFunctionExpressions = infixFunctionExpressions
        self.operatorFunctionExpressions = operatorFunctionExpressions
        self.explicitCallExpressions = explicitCallExpressions
        self.receiverExpressionArgsCallExpressions = receiverExpressionArgsCallExpressions
        self.typeQualifierCallExpressions = typeQualifierCallExpressions
        self.incrementDecrementExpressions = incrementDecrementExpressions
        self.incrementDecrementValueExpressions = incrementDecrementValueExpressions
        self.callResultCompoundAssignmentBlocks = callResultCompoundAssignmentBlocks
        self.nullAssertedCompoundAssignReads = nullAssertedCompoundAssignReads
        self.nonFunctionLambdaLabels = nonFunctionLambdaLabels
        self.incrementDecrementCachedValues = incrementDecrementCachedValues
        self.expressionAnnotations = expressionAnnotations
        self.anonymousFunctionExpressions = anonymousFunctionExpressions
        self.labeledAnonymousFunctionExpressions = labeledAnonymousFunctionExpressions
        self.parenthesizedExpressions = parenthesizedExpressions
        self.localFunContextReceivers = localFunContextReceivers
        self.localInlineFunctionExpressions = localInlineFunctionExpressions
        self.localBodilessExemptFunctionExpressions = localBodilessExemptFunctionExpressions
        self.localAbstractFunctionExpressions = localAbstractFunctionExpressions
        self.destructuringDeclLayouts = destructuringDeclLayouts
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        declarations = try container.decode([Decl].self, forKey: .declarations)
        expressions = try container.decode([Expr].self, forKey: .expressions)
        typeRefs = try container.decode([TypeRef].self, forKey: .typeRefs)
        loopLabels = try container.decode([ExprID: InternedString].self, forKey: .loopLabels)
        whenSubjectVarNames = try container.decode([ExprID: InternedString].self, forKey: .whenSubjectVarNames)
        whenSubjectTypeRefs = try container.decodeIfPresent(
            [ExprID: TypeRefID].self, forKey: .whenSubjectTypeRefs
        ) ?? [:]
        forVariableTypeRefs = try container.decodeIfPresent(
            [ExprID: TypeRefID].self, forKey: .forVariableTypeRefs
        ) ?? [:]
        lambdaParamTypeRefs = try container.decode([ExprID: [TypeRefID?]].self, forKey: .lambdaParamTypeRefs)
        callableRefReceiverTypeRefs = try container.decodeIfPresent(
            [ExprID: TypeRefID].self,
            forKey: .callableRefReceiverTypeRefs
        ) ?? [:]
        infixCallExpressions = try container.decodeIfPresent(Set<ExprID>.self, forKey: .infixCallExpressions) ?? []
        infixFunctionExpressions = try container.decodeIfPresent(Set<ExprID>.self, forKey: .infixFunctionExpressions) ?? []
        operatorFunctionExpressions = try container.decodeIfPresent(Set<ExprID>.self, forKey: .operatorFunctionExpressions) ?? []
        explicitCallExpressions = try container.decode(Set<ExprID>.self, forKey: .explicitCallExpressions)
        receiverExpressionArgsCallExpressions = try container.decodeIfPresent(
            Set<ExprID>.self,
            forKey: .receiverExpressionArgsCallExpressions
        ) ?? []
        typeQualifierCallExpressions = try container.decodeIfPresent(
            Set<ExprID>.self,
            forKey: .typeQualifierCallExpressions
        ) ?? []
        incrementDecrementExpressions = try container.decodeIfPresent(
            Set<ExprID>.self,
            forKey: .incrementDecrementExpressions
        ) ?? []
        incrementDecrementValueExpressions = try container.decodeIfPresent(
            Set<ExprID>.self,
            forKey: .incrementDecrementValueExpressions
        ) ?? []
        callResultCompoundAssignmentBlocks = try container.decodeIfPresent(
            Set<ExprID>.self, forKey: .callResultCompoundAssignmentBlocks
        ) ?? []
        nullAssertedCompoundAssignReads = try container.decodeIfPresent(
            Set<ExprID>.self, forKey: .nullAssertedCompoundAssignReads
        ) ?? []
        nonFunctionLambdaLabels = try container.decodeIfPresent(
            Set<ExprID>.self,
            forKey: .nonFunctionLambdaLabels
        ) ?? []
        incrementDecrementCachedValues = try container.decodeIfPresent(
            [ExprID: ExprID].self,
            forKey: .incrementDecrementCachedValues
        ) ?? [:]
        expressionAnnotations = try container.decodeIfPresent(
            [ExprID: [AnnotationNode]].self, forKey: .expressionAnnotations
        ) ?? [:]
        anonymousFunctionExpressions = try container.decodeIfPresent(
            Set<ExprID>.self, forKey: .anonymousFunctionExpressions
        ) ?? []
        labeledAnonymousFunctionExpressions = try container.decodeIfPresent(
            Set<ExprID>.self, forKey: .labeledAnonymousFunctionExpressions
        ) ?? []
        parenthesizedExpressions = try container.decodeIfPresent(
            Set<ExprID>.self, forKey: .parenthesizedExpressions
        ) ?? []
        localFunContextReceivers = try container.decodeIfPresent(
            [ExprID: [ContextReceiverDecl]].self, forKey: .localFunContextReceivers
        ) ?? [:]
        localInlineFunctionExpressions = try container.decodeIfPresent(
            Set<ExprID>.self, forKey: .localInlineFunctionExpressions
        ) ?? []
        localBodilessExemptFunctionExpressions = try container.decodeIfPresent(
            Set<ExprID>.self, forKey: .localBodilessExemptFunctionExpressions
        ) ?? []
        localAbstractFunctionExpressions = try container.decodeIfPresent(
            Set<ExprID>.self, forKey: .localAbstractFunctionExpressions
        ) ?? []
        destructuringDeclLayouts = try container.decodeIfPresent(
            [ExprID: DestructuringDeclLayout].self, forKey: .destructuringDeclLayouts
        ) ?? [:]
    }
}

fileprivate struct ASTExpressionRangeIndex: Sendable {
    fileprivate struct Entry: Sendable {
        let startOffset: Int
        let endOffset: Int
        let exprID: ExprID
    }

    /// Lean-driven scan: same binary-search-then-reverse-scan algorithm,
    /// fed with `(start, end, id)` triples and the query offset.
    private func leanInnermostExpr(entries: [Entry], offset: Int) -> ExprID? {
        var words: [UInt64] = []
        words.reserveCapacity(3 * entries.count)
        for entry in entries {
            words.append(UInt64(entry.startOffset))
            words.append(UInt64(entry.endOffset))
            words.append(UInt64(Int64(entry.exprID.rawValue)))
        }
        let outcome = requireLeanResult(LeanParser.innermostExpr(entries: words, offset: UInt64(offset)))
        guard let raw = outcome else { return nil }
        return ExprID(rawValue: Int32(truncatingIfNeeded: raw))
    }

    private let entriesByFile: [FileID: [Entry]]

    fileprivate init(entriesByFile: [FileID: [Entry]]) {
        self.entriesByFile = entriesByFile
    }

    /// The scan is limited to the requested file and
    /// compares expression IDs explicitly so equal-width ties retain the
    /// arena insertion-order behavior of the linear resolver.
    fileprivate func innermostExpr(at offset: Int, in fileID: FileID) -> ExprID? {
        guard let entries = entriesByFile[fileID], !entries.isEmpty else {
            return nil
        }

        return leanInnermostExpr(entries: entries, offset: offset)
    }
}

struct ASTCallArgumentParent: Equatable {
    let callExprID: ExprID
    let argumentIndex: Int
}

public final class ASTArena: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: ASTArenaSnapshot
    private var _expressionRangeIndex: ASTExpressionRangeIndex?
    private var _callArgumentParentsByExpr: [ExprID: [ASTCallArgumentParent]]?

    public var decls: [Decl] {
        lock.lock()
        defer { lock.unlock() }
        return storage.declarations
    }

    public var exprs: [Expr] {
        lock.lock()
        defer { lock.unlock() }
        return storage.expressions
    }

    // Valid only while building one file. Snapshots must not retain CST state.
    var parsedLoops = ParsedLoopBoundaries()

    public init() {
        storage = ASTArenaSnapshot(
            declarations: [], expressions: [], typeRefs: [],
            loopLabels: [:], whenSubjectVarNames: [:]
        )
    }

    public init(snapshot: ASTArenaSnapshot) {
        storage = snapshot
    }

    public func snapshot() -> ASTArenaSnapshot {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    /// Append one worker's arena after the existing incremental prefix. Internal
    /// edges and side-table keys/values all receive the same namespace offsets.
    /// Callers publish snapshots in input-file order, never completion order.
    func appendFileSnapshot(
        _ snapshot: ASTArenaSnapshot,
        sharedStringCount: Int,
        addedStrings: [InternedString]
    ) -> ASTIDRemapper {
        lock.lock()
        defer { lock.unlock() }
        let remapper = ASTIDRemapper(
            declOffset: Int32(storage.declarations.count),
            exprOffset: Int32(storage.expressions.count),
            typeRefOffset: Int32(storage.typeRefs.count),
            sharedStringCount: sharedStringCount,
            addedStrings: addedStrings
        )
        storage.declarations.append(contentsOf: snapshot.declarations.map { remapper.remap($0) })
        storage.expressions.append(contentsOf: snapshot.expressions.map { remapper.remap($0) })
        storage.typeRefs.append(contentsOf: snapshot.typeRefs.map { remapper.remap($0) })
        _expressionRangeIndex = nil
        _callArgumentParentsByExpr = nil
        for (key, value) in snapshot.loopLabels {
            storage.loopLabels[remapper.remap(key)] = remapper.remap(value)
        }
        for (key, value) in snapshot.whenSubjectVarNames {
            storage.whenSubjectVarNames[remapper.remap(key)] = remapper.remap(value)
        }
        for (key, value) in snapshot.whenSubjectTypeRefs {
            storage.whenSubjectTypeRefs[remapper.remap(key)] = remapper.remap(value)
        }
        for (key, value) in snapshot.forVariableTypeRefs {
            storage.forVariableTypeRefs[remapper.remap(key)] = remapper.remap(value)
        }
        for (key, value) in snapshot.lambdaParamTypeRefs {
            storage.lambdaParamTypeRefs[remapper.remap(key)] = value.map { $0.map { remapper.remap($0) } }
        }
        for (key, value) in snapshot.callableRefReceiverTypeRefs {
            storage.callableRefReceiverTypeRefs[remapper.remap(key)] = remapper.remap(value)
        }
        for (key, value) in snapshot.incrementDecrementCachedValues {
            storage.incrementDecrementCachedValues[remapper.remap(key)] = remapper.remap(value)
        }
        for (key, value) in snapshot.expressionAnnotations {
            storage.expressionAnnotations[remapper.remap(key)] = value.map { remapper.remap($0) }
        }
        for (key, value) in snapshot.localFunContextReceivers {
            storage.localFunContextReceivers[remapper.remap(key)] = value.map { remapper.remap($0) }
        }
        storage.localInlineFunctionExpressions.formUnion(
            snapshot.localInlineFunctionExpressions.map { remapper.remap($0) }
        )
        storage.localBodilessExemptFunctionExpressions.formUnion(
            snapshot.localBodilessExemptFunctionExpressions.map { remapper.remap($0) }
        )
        storage.localAbstractFunctionExpressions.formUnion(
            snapshot.localAbstractFunctionExpressions.map { remapper.remap($0) }
        )
        for (key, value) in snapshot.destructuringDeclLayouts {
            storage.destructuringDeclLayouts[remapper.remap(key)] = DestructuringDeclLayout(
                syntax: value.syntax,
                properties: value.properties.map { $0.map { remapper.remap($0) } },
                mutableFlags: value.mutableFlags,
                entryTypeRefs: value.entryTypeRefs.mapValues { remapper.remap($0) }
            )
        }
        storage.anonymousFunctionExpressions.formUnion(snapshot.anonymousFunctionExpressions.map { remapper.remap($0) })
        storage.labeledAnonymousFunctionExpressions.formUnion(snapshot.labeledAnonymousFunctionExpressions.map { remapper.remap($0) })
        storage.infixCallExpressions.formUnion(snapshot.infixCallExpressions.map { remapper.remap($0) })
        storage.infixFunctionExpressions.formUnion(snapshot.infixFunctionExpressions.map { remapper.remap($0) })
        storage.operatorFunctionExpressions.formUnion(snapshot.operatorFunctionExpressions.map { remapper.remap($0) })
        storage.explicitCallExpressions.formUnion(snapshot.explicitCallExpressions.map { remapper.remap($0) })
        storage.receiverExpressionArgsCallExpressions.formUnion(snapshot.receiverExpressionArgsCallExpressions.map { remapper.remap($0) })
        storage.typeQualifierCallExpressions.formUnion(snapshot.typeQualifierCallExpressions.map { remapper.remap($0) })
        storage.incrementDecrementExpressions.formUnion(snapshot.incrementDecrementExpressions.map { remapper.remap($0) })
        storage.incrementDecrementValueExpressions.formUnion(snapshot.incrementDecrementValueExpressions.map { remapper.remap($0) })
        storage.callResultCompoundAssignmentBlocks.formUnion(snapshot.callResultCompoundAssignmentBlocks.map { remapper.remap($0) })
        storage.nullAssertedCompoundAssignReads.formUnion(snapshot.nullAssertedCompoundAssignReads.map { remapper.remap($0) })
        storage.nonFunctionLambdaLabels.formUnion(snapshot.nonFunctionLambdaLabels.map { remapper.remap($0) })
        storage.parenthesizedExpressions.formUnion(snapshot.parenthesizedExpressions.map { remapper.remap($0) })
        return remapper
    }

    public func appendDecl(_ decl: Decl) -> DeclID {
        lock.lock()
        defer { lock.unlock() }
        let id = Int32(storage.declarations.count)
        storage.declarations.append(decl)
        return DeclID(rawValue: id)
    }

    public func prependExpressionAnnotations(_ annotations: [AnnotationNode], for exprID: ExprID) {
        lock.lock()
        defer { lock.unlock() }
        storage.expressionAnnotations[exprID] = annotations + (storage.expressionAnnotations[exprID] ?? [])
    }

    public func expressionAnnotations(for exprID: ExprID) -> [AnnotationNode] {
        lock.lock()
        defer { lock.unlock() }
        return storage.expressionAnnotations[exprID] ?? []
    }

    public var annotatedExpressions: [ExprID: [AnnotationNode]] {
        lock.lock()
        defer { lock.unlock() }
        return storage.expressionAnnotations
    }

    public func markAnonymousFunction(_ exprID: ExprID) {
        lock.lock()
        defer { lock.unlock() }
        storage.anonymousFunctionExpressions.insert(exprID)
    }

    public func isAnonymousFunction(_ exprID: ExprID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return storage.anonymousFunctionExpressions.contains(exprID)
    }

    public func markLabeledAnonymousFunction(_ exprID: ExprID) {
        lock.lock()
        defer { lock.unlock() }
        storage.labeledAnonymousFunctionExpressions.insert(exprID)
    }

    public func isLabeledAnonymousFunction(_ exprID: ExprID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return storage.labeledAnonymousFunctionExpressions.contains(exprID)
    }

    public func setLocalFunContextReceivers(_ receivers: [ContextReceiverDecl], for exprID: ExprID) {
        lock.lock()
        defer { lock.unlock() }
        storage.localFunContextReceivers[exprID] = receivers
    }

    public func setDestructuringDeclLayout(_ layout: DestructuringDeclLayout, for exprID: ExprID) {
        lock.lock()
        defer { lock.unlock() }
        storage.destructuringDeclLayouts[exprID] = layout
    }

    public func destructuringDeclLayout(for exprID: ExprID) -> DestructuringDeclLayout? {
        lock.lock()
        defer { lock.unlock() }
        return storage.destructuringDeclLayouts[exprID]
    }

    public func localFunContextReceivers(for exprID: ExprID) -> [ContextReceiverDecl] {
        lock.lock()
        defer { lock.unlock() }
        return storage.localFunContextReceivers[exprID] ?? []
    }

    public func setCallableRefReceiverTypeRef(_ exprID: ExprID, typeRef: TypeRefID) {
        lock.lock()
        defer { lock.unlock() }
        storage.callableRefReceiverTypeRefs[exprID] = typeRef
    }

    public func callableRefReceiverTypeRef(for exprID: ExprID) -> TypeRefID? {
        lock.lock()
        defer { lock.unlock() }
        return storage.callableRefReceiverTypeRefs[exprID]
    }

    public func decl(_ id: DeclID) -> Decl? {
        let index = Int(id.rawValue)
        lock.lock()
        defer { lock.unlock() }
        guard storage.declarations.indices.contains(index) else { return nil }
        return storage.declarations[index]
    }

    func replaceDecl(_ id: DeclID, with decl: Decl) {
        lock.lock()
        defer { lock.unlock() }
        storage.declarations[Int(id.rawValue)] = decl
    }

    public func declarations() -> [Decl] {
        lock.lock()
        defer { lock.unlock() }
        return storage.declarations
    }

    public var declCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return storage.declarations.count
    }

    public func appendExpr(_ expr: Expr) -> ExprID {
        lock.lock()
        defer { lock.unlock() }
        let id = ExprID(rawValue: Int32(storage.expressions.count))
        storage.expressions.append(expr)
        _expressionRangeIndex = nil
        if _callArgumentParentsByExpr != nil {
            Self.addCallArgumentParents(from: expr, callExprID: id, into: &_callArgumentParentsByExpr!)
        }
        return id
    }

    func callArgumentParents(of argumentExprID: ExprID) -> [ASTCallArgumentParent] {
        lock.lock()
        defer { lock.unlock() }

        if _callArgumentParentsByExpr == nil {
            var parentsByExpr: [ExprID: [ASTCallArgumentParent]] = [:]
            for (index, expr) in storage.expressions.enumerated() {
                let callExprID = ExprID(rawValue: Int32(index))
                Self.addCallArgumentParents(from: expr, callExprID: callExprID, into: &parentsByExpr)
            }
            _callArgumentParentsByExpr = parentsByExpr
        }

        return _callArgumentParentsByExpr?[argumentExprID] ?? []
    }

    private static func addCallArgumentParents(
        from expression: Expr,
        callExprID: ExprID,
        into parentsByExpr: inout [ExprID: [ASTCallArgumentParent]]
    ) {
        let arguments: [CallArgument]
        switch expression {
        case let .call(_, _, args, _),
             let .memberCall(_, _, _, args, _),
             let .safeMemberCall(_, _, _, args, _):
            arguments = args
        default:
            return
        }

        var seenArgumentExprs: Set<ExprID> = []
        for (argumentIndex, argument) in arguments.enumerated() where seenArgumentExprs.insert(argument.expr).inserted {
            parentsByExpr[argument.expr, default: []].append(
                ASTCallArgumentParent(callExprID: callExprID, argumentIndex: argumentIndex)
            )
        }
    }

    public func expr(_ id: ExprID) -> Expr? {
        let index = Int(id.rawValue)
        lock.lock()
        defer { lock.unlock() }
        guard storage.expressions.indices.contains(index) else { return nil }
        return storage.expressions[index]
    }

    public func exprRange(_ id: ExprID) -> SourceRange? {
        guard let expr = expr(id) else {
            return nil
        }
        return Self.expressionRange(of: expr)
    }

    public func indexedInnermostExpr(at offset: Int, in fileID: FileID) -> ExprID? {
        lock.lock()
        defer { lock.unlock() }
        guard offset >= 0 else { return nil }
        return expressionRangeIndexLocked().innermostExpr(at: offset, in: fileID)
    }

    fileprivate func prepareExpressionRangeIndex() {
        lock.lock()
        defer { lock.unlock() }
        _ = expressionRangeIndexLocked()
    }

    private func expressionRangeIndexLocked() -> ASTExpressionRangeIndex {
        if let _expressionRangeIndex {
            return _expressionRangeIndex
        }
        var entriesByFile: [FileID: [ASTExpressionRangeIndex.Entry]] = [:]
        for (index, expr) in storage.expressions.enumerated() {
            guard let range = Self.expressionRange(of: expr),
                  range.start.file == range.end.file else { continue }
            entriesByFile[range.start.file, default: []].append(
                ASTExpressionRangeIndex.Entry(
                    startOffset: range.start.offset,
                    endOffset: range.end.offset,
                    exprID: ExprID(rawValue: Int32(index))
                )
            )
        }

        for fileID in entriesByFile.keys {
            entriesByFile[fileID]?.sort {
                if $0.startOffset != $1.startOffset {
                    return $0.startOffset < $1.startOffset
                }
                if $0.endOffset != $1.endOffset {
                    return $0.endOffset < $1.endOffset
                }
                return $0.exprID.rawValue < $1.exprID.rawValue
            }
        }

        let index = ASTExpressionRangeIndex(entriesByFile: entriesByFile)
        _expressionRangeIndex = index
        return index
    }

    private static func expressionRange(of expr: Expr) -> SourceRange? {
        switch expr {
        case let .intLiteral(_, range),
             let .longLiteral(_, range),
             let .uintLiteral(_, range),
             let .ulongLiteral(_, range),
             let .floatLiteral(_, range),
             let .doubleLiteral(_, range),
             let .charLiteral(_, range),
             let .nullLiteral(range),
             let .boolLiteral(_, range),
             let .stringLiteral(_, range),
             let .nameRef(_, range),
             let .forExpr(_, _, _, _, range),
             let .whileExpr(_, _, _, range),
             let .doWhileExpr(_, _, _, range),
             let .breakExpr(_, range),
             let .continueExpr(_, range),
             let .localDecl(_, _, _, _, _, _, range),
             let .localAssign(_, _, range),
             let .memberAssign(_, _, _, range),
             let .safeMemberAssign(_, _, _, range),
             let .indexedAssign(_, _, _, range),
             let .call(_, _, _, range),
             let .memberCall(_, _, _, _, range),
             let .indexedAccess(_, _, range),
             let .indexedCompoundAssign(_, _, _, _, range),
             let .memberCompoundAssign(_, _, _, _, range),
             let .binary(_, _, _, range),
             let .whenExpr(_, _, _, range),
             let .returnExpr(_, _, range),
             let .ifExpr(_, _, _, range),
             let .tryExpr(_, _, _, range),
             let .unaryExpr(_, _, range),
             let .isCheck(_, _, _, range),
             let .asCast(_, _, _, range),
             let .nullAssert(_, range),
             let .safeMemberCall(_, _, _, _, range),
             let .compoundAssign(_, _, _, range),
             let .stringTemplate(_, range),
             let .throwExpr(_, range),
             let .lambdaLiteral(_, _, _, range),
             let .objectLiteral(_, _, range),
             let .callableRef(_, _, range),
             let .localFunDecl(_, _, _, _, _, _, range, _, _),
             let .localNominalDecl(_, range),
             let .blockExpr(_, _, range),
             let .superRef(_, _, range),
             let .thisRef(_, range),
             let .inExpr(_, _, range),
             let .notInExpr(_, _, range),
             let .destructuringDecl(_, _, _, range),
             let .forDestructuringExpr(_, _, _, _, range):
            return range
        }
    }

    public func setLoopLabel(_ label: InternedString, for exprID: ExprID) {
        lock.lock()
        defer { lock.unlock() }
        storage.loopLabels[exprID] = label
    }

    public func loopLabel(for exprID: ExprID) -> InternedString? {
        lock.lock()
        defer { lock.unlock() }
        return storage.loopLabels[exprID]
    }

    public func setWhenSubjectVarName(_ name: InternedString, for exprID: ExprID) {
        lock.lock()
        defer { lock.unlock() }
        storage.whenSubjectVarNames[exprID] = name
    }

    public func whenSubjectVarName(for exprID: ExprID) -> InternedString? {
        lock.lock()
        defer { lock.unlock() }
        return storage.whenSubjectVarNames[exprID]
    }

    public func setWhenSubjectTypeRef(_ typeRef: TypeRefID, for exprID: ExprID) {
        lock.lock()
        defer { lock.unlock() }
        storage.whenSubjectTypeRefs[exprID] = typeRef
    }

    public func setForVariableTypeRef(_ typeRef: TypeRefID, for exprID: ExprID) {
        lock.lock()
        defer { lock.unlock() }
        storage.forVariableTypeRefs[exprID] = typeRef
    }

    public func forVariableTypeRef(for exprID: ExprID) -> TypeRefID? {
        lock.lock()
        defer { lock.unlock() }
        return storage.forVariableTypeRefs[exprID]
    }

    public func whenSubjectTypeRef(for exprID: ExprID) -> TypeRefID? {
        lock.lock()
        defer { lock.unlock() }
        return storage.whenSubjectTypeRefs[exprID]
    }

    public func setLambdaParamTypeRefs(_ typeRefs: [TypeRefID?], for exprID: ExprID) {
        lock.lock()
        defer { lock.unlock() }
        storage.lambdaParamTypeRefs[exprID] = typeRefs
    }

    public func lambdaParamTypeRefs(for exprID: ExprID) -> [TypeRefID?]? {
        lock.lock()
        defer { lock.unlock() }
        return storage.lambdaParamTypeRefs[exprID]
    }

    public func markInfixFunction(_ exprID: ExprID) {
        lock.lock()
        defer { lock.unlock() }
        storage.infixFunctionExpressions.insert(exprID)
    }

    public func isInfixFunction(_ exprID: ExprID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return storage.infixFunctionExpressions.contains(exprID)
    }

    public func markOperatorFunction(_ exprID: ExprID) {
        lock.lock()
        defer { lock.unlock() }
        storage.operatorFunctionExpressions.insert(exprID)
    }

    public func isOperatorFunction(_ exprID: ExprID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return storage.operatorFunctionExpressions.contains(exprID)
    }

    func explicitLocalOperatorFunctionIDs() -> [ExprID] {
        lock.lock()
        defer { lock.unlock() }
        return storage.operatorFunctionExpressions.sorted { $0.rawValue < $1.rawValue }
    }

    public func markLocalInlineFunction(_ exprID: ExprID) {
        lock.lock()
        defer { lock.unlock() }
        storage.localInlineFunctionExpressions.insert(exprID)
    }

    public func isLocalInlineFunction(_ exprID: ExprID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return storage.localInlineFunctionExpressions.contains(exprID)
    }

    public func markLocalBodilessExemptFunction(_ exprID: ExprID) {
        lock.lock()
        defer { lock.unlock() }
        storage.localBodilessExemptFunctionExpressions.insert(exprID)
    }

    public func isLocalBodilessExemptFunction(_ exprID: ExprID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return storage.localBodilessExemptFunctionExpressions.contains(exprID)
    }

    public func markLocalAbstractFunction(_ exprID: ExprID) {
        lock.lock()
        defer { lock.unlock() }
        storage.localAbstractFunctionExpressions.insert(exprID)
    }

    public func isLocalAbstractFunction(_ exprID: ExprID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return storage.localAbstractFunctionExpressions.contains(exprID)
    }

    public func markInfixCall(_ exprID: ExprID) {
        lock.lock()
        defer { lock.unlock() }
        storage.infixCallExpressions.insert(exprID)
    }

    public func isInfixCall(_ exprID: ExprID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return storage.infixCallExpressions.contains(exprID)
    }

    public func markExplicitCall(_ exprID: ExprID) {
        lock.lock()
        defer { lock.unlock() }
        storage.explicitCallExpressions.insert(exprID)
    }

    public func isExplicitCall(_ exprID: ExprID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return storage.explicitCallExpressions.contains(exprID)
    }

    public func markTypeQualifierCall(_ exprID: ExprID) {
        lock.lock()
        defer { lock.unlock() }
        storage.typeQualifierCallExpressions.insert(exprID)
    }

    public func isTypeQualifierCall(_ exprID: ExprID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return storage.typeQualifierCallExpressions.contains(exprID)
    }

    public func markReceiverExpressionArgsCall(_ exprID: ExprID) {
        lock.lock()
        defer { lock.unlock() }
        storage.receiverExpressionArgsCallExpressions.insert(exprID)
    }

    public func isReceiverExpressionArgsCall(_ exprID: ExprID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return storage.receiverExpressionArgsCallExpressions.contains(exprID)
    }

    public func markCallResultCompoundAssignmentBlock(_ exprID: ExprID) {
        lock.lock()
        defer { lock.unlock() }
        storage.callResultCompoundAssignmentBlocks.insert(exprID)
    }

    public func isCallResultCompoundAssignmentBlock(_ exprID: ExprID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return storage.callResultCompoundAssignmentBlocks.contains(exprID)
    }

    public func markNullAssertedCompoundAssignRead(_ exprID: ExprID) {
        lock.lock()
        defer { lock.unlock() }
        storage.nullAssertedCompoundAssignReads.insert(exprID)
    }

    public func isNullAssertedCompoundAssignRead(_ exprID: ExprID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return storage.nullAssertedCompoundAssignReads.contains(exprID)
    }

    public func markIncrementDecrement(
        _ exprID: ExprID,
        cachedValue: ExprID? = nil,
        returnsValue: Bool = false
    ) {
        lock.lock()
        defer { lock.unlock() }
        storage.incrementDecrementExpressions.insert(exprID)
        if returnsValue {
            storage.incrementDecrementValueExpressions.insert(exprID)
        }
        if let cachedValue {
            storage.incrementDecrementCachedValues[exprID] = cachedValue
        }
    }

    public func incrementDecrementCachedValue(for exprID: ExprID) -> ExprID? {
        lock.lock()
        defer { lock.unlock() }
        return storage.incrementDecrementCachedValues[exprID]
    }

    public func isIncrementDecrement(_ exprID: ExprID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return storage.incrementDecrementExpressions.contains(exprID)
    }

    public func incrementDecrementReturnsValue(_ exprID: ExprID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return storage.incrementDecrementValueExpressions.contains(exprID)
    }

    public func markNonFunctionLambdaLabel(_ exprID: ExprID) {
        lock.lock()
        defer { lock.unlock() }
        storage.nonFunctionLambdaLabels.insert(exprID)
    }

    public func isNonFunctionLambdaLabel(_ exprID: ExprID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return storage.nonFunctionLambdaLabels.contains(exprID)
    }

    public func markParenthesized(_ exprID: ExprID) {
        lock.lock()
        defer { lock.unlock() }
        storage.parenthesizedExpressions.insert(exprID)
    }

    public func isParenthesized(_ exprID: ExprID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return storage.parenthesizedExpressions.contains(exprID)
    }

    public func appendTypeRef(_ typeRef: TypeRef) -> TypeRefID {
        lock.lock()
        defer { lock.unlock() }
        let id = TypeRefID(rawValue: Int32(storage.typeRefs.count))
        storage.typeRefs.append(typeRef)
        return id
    }

    public func typeRef(_ id: TypeRefID) -> TypeRef? {
        let index = Int(id.rawValue)
        lock.lock()
        defer { lock.unlock() }
        guard storage.typeRefs.indices.contains(index) else { return nil }
        return storage.typeRefs[index]
    }
}

public final class ASTModule {
    public let files: [ASTFile]
    public let arena: ASTArena
    public let declarationCount: Int
    public let tokenCount: Int
    public let activeDeclsByFileRawID: [Int32: [DeclID]]
    var uncheckedBodyRanges: [FileID: [SourceRange]] = [:]

    public let sortedFiles: [ASTFile]

    private let filesByID: [FileID: ASTFile]

    public init(
        files: [ASTFile],
        arena: ASTArena,
        declarationCount: Int,
        tokenCount: Int,
        activeDeclsByFileRawID: [Int32: [DeclID]] = [:]
    ) {
        self.files = files
        self.arena = arena
        self.declarationCount = declarationCount
        self.tokenCount = tokenCount
        self.activeDeclsByFileRawID = activeDeclsByFileRawID
        sortedFiles = files.sorted(by: { $0.fileID.rawValue < $1.fileID.rawValue })
        filesByID = Dictionary(
            files.map { ($0.fileID, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        arena.prepareExpressionRangeIndex()
    }

    func makeSemaWorkerAST() -> ASTModule {
        ASTModule(workerSnapshotOf: self)
    }

    private init(workerSnapshotOf module: ASTModule) {
        files = module.files
        arena = ASTArena(snapshot: module.arena.snapshot())
        declarationCount = module.declarationCount
        tokenCount = module.tokenCount
        activeDeclsByFileRawID = module.activeDeclsByFileRawID
        sortedFiles = module.sortedFiles
        filesByID = module.filesByID
    }

    public func file(for fileID: FileID) -> ASTFile? {
        filesByID[fileID]
    }

    public var activeDeclarationIDs: Set<DeclID> {
        let activeDecls = activeDeclsByFileRawID.values.flatMap { $0 }
        if !activeDecls.isEmpty {
            return Set(activeDecls)
        }
        return Set((0 ..< arena.declCount).map { DeclID(rawValue: Int32($0)) })
    }

    public convenience init(declarationCount: Int, tokenCount: Int) {
        self.init(files: [], arena: ASTArena(), declarationCount: declarationCount, tokenCount: tokenCount)
    }
}
