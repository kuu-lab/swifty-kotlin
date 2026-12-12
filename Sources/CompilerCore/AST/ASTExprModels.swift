public enum TypeArgRef: Equatable, Codable {
    case invariant(TypeRefID)
    case out(TypeRefID)
    case `in`(TypeRefID)
    case star
}

public struct NamedTypeSegment: Equatable, Codable {
    public let name: InternedString
    public let args: [TypeArgRef]

    public init(name: InternedString, args: [TypeArgRef] = []) {
        self.name = name
        self.args = args
    }
}

struct NamedTypeRef {
    let segments: [NamedTypeSegment]
    let nullable: Bool

    init(segments: [NamedTypeSegment], nullable: Bool) {
        self.segments = segments
        self.nullable = nullable
    }

    var path: [InternedString] {
        segments.map(\.name)
    }

    var args: [TypeArgRef] {
        segments.flatMap(\.args)
    }

    func args(in segmentIndices: Set<Int>) -> [TypeArgRef] {
        segments.enumerated().flatMap { index, segment in
            segmentIndices.contains(index) ? segment.args : []
        }
    }
}

public enum TypeRef: Equatable, Codable {
    case named(path: [InternedString], args: [TypeArgRef], nullable: Bool)
    case qualifiedNamed(segments: [NamedTypeSegment], nullable: Bool)
    case functionType(contextReceivers: [TypeRefID], receiver: TypeRefID?, params: [TypeRefID], returnType: TypeRefID, isSuspend: Bool, nullable: Bool)
    case intersection(parts: [TypeRefID])
    case annotated(base: TypeRefID, annotations: [AnnotationNode])

    var namedType: NamedTypeRef? {
        switch self {
        case let .named(path, args, nullable):
            let segments = path.enumerated().map { index, name in
                NamedTypeSegment(name: name, args: index == path.count - 1 ? args : [])
            }
            return NamedTypeRef(segments: segments, nullable: nullable)
        case let .qualifiedNamed(segments, nullable):
            return NamedTypeRef(segments: segments, nullable: nullable)
        case .functionType, .intersection, .annotated:
            return nil
        }
    }
}

public enum BinaryOp: Equatable, Codable, Sendable {
    case add
    case subtract
    case multiply
    case divide
    case modulo
    case equal
    case notEqual
    case identityEqual
    case notIdentityEqual
    case lessThan
    case lessOrEqual
    case greaterThan
    case greaterOrEqual
    case logicalAnd
    case logicalOr
    case elvis
    case rangeTo
    case rangeUntil
    case downTo
    case step
    case bitwiseAnd
    case bitwiseOr
    case bitwiseXor
    case shl
    case shr
    case ushr

    public var kotlinFunctionName: String {
        switch self {
        case .add: "plus"
        case .subtract: "minus"
        case .multiply: "times"
        case .divide: "div"
        case .modulo: "rem"
        case .equal: "equals"
        case .notEqual: "equals"
        // `===`/`!==` are compiler intrinsics (raw identity comparison) with no
        // backing Kotlin function; Sema never routes them through operator-function
        // lookup, so this value is unreachable in practice.
        case .identityEqual, .notIdentityEqual: ""
        case .lessThan, .lessOrEqual, .greaterThan, .greaterOrEqual: "compareTo"
        case .logicalAnd: "and"
        case .logicalOr: "or"
        case .elvis: "elvis"
        case .rangeTo: "rangeTo"
        case .rangeUntil: "rangeUntil"
        case .downTo: "downTo"
        case .step: "step"
        case .bitwiseAnd: "and"
        case .bitwiseOr: "or"
        case .bitwiseXor: "xor"
        case .shl: "shl"
        case .shr: "shr"
        case .ushr: "ushr"
        }
    }
}

public enum UnaryOp: Equatable, Codable {
    case not
    case unaryPlus
    case unaryMinus

    public var kotlinFunctionName: String {
        switch self {
        case .not: "not"
        case .unaryPlus: "unaryPlus"
        case .unaryMinus: "unaryMinus"
        }
    }
}

public enum CompoundAssignOp: Equatable, Codable {
    case plusAssign
    case minusAssign
    case timesAssign
    case divAssign
    case modAssign

    public var kotlinFunctionName: String {
        switch self {
        case .plusAssign: "plusAssign"
        case .minusAssign: "minusAssign"
        case .timesAssign: "timesAssign"
        case .divAssign: "divAssign"
        case .modAssign: "remAssign"
        }
    }
}

public struct WhenBranch: Equatable, Codable {
    public let conditions: [ExprID]
    public let guard_: ExprID?
    public let body: ExprID
    public let range: SourceRange

    public init(conditions: [ExprID], guard: ExprID? = nil, body: ExprID, range: SourceRange) {
        self.conditions = conditions
        self.guard_ = `guard`
        self.body = body
        self.range = range
    }
}

public struct CallArgument: Equatable, Codable {
    public let label: InternedString?
    public let isSpread: Bool
    public let isTrailingLambda: Bool
    public let expr: ExprID

    public init(label: InternedString? = nil, isSpread: Bool = false, isTrailingLambda: Bool = false, expr: ExprID) {
        self.label = label
        self.isSpread = isSpread
        self.isTrailingLambda = isTrailingLambda
        self.expr = expr
    }
}

public struct CatchClause: Equatable, Codable {
    public let paramName: InternedString?
    public let paramType: TypeRefID?
    public let body: ExprID
    public let range: SourceRange

    public init(paramName: InternedString? = nil, paramType: TypeRefID? = nil, body: ExprID, range: SourceRange) {
        self.paramName = paramName
        self.paramType = paramType
        self.body = body
        self.range = range
    }
}

public enum StringTemplatePart: Equatable, Codable {
    case literal(InternedString)
    case expression(ExprID)
}

public enum ForDestructuringSyntax: Equatable, Codable {
    case parentheses
    case squareBrackets
}

public struct DestructuringDeclLayout: Equatable, Codable {
    public var syntax: ForDestructuringSyntax
    public var properties: [InternedString?]
    public var mutableFlags: [Bool]
    public var entryTypeRefs: [Int: TypeRefID]

    public init(
        syntax: ForDestructuringSyntax,
        properties: [InternedString?],
        mutableFlags: [Bool],
        entryTypeRefs: [Int: TypeRefID] = [:]
    ) {
        self.syntax = syntax
        self.properties = properties
        self.mutableFlags = mutableFlags
        self.entryTypeRefs = entryTypeRefs
    }
}

public enum Expr: Equatable, Codable {
    case intLiteral(Int64, SourceRange)
    case longLiteral(Int64, SourceRange)
    case uintLiteral(UInt64, SourceRange)
    case ulongLiteral(UInt64, SourceRange)
    case floatLiteral(Double, SourceRange)
    case doubleLiteral(Double, SourceRange)
    case charLiteral(UInt32, SourceRange)
    case nullLiteral(SourceRange)
    case boolLiteral(Bool, SourceRange)
    case stringLiteral(InternedString, SourceRange)
    case stringTemplate(parts: [StringTemplatePart], range: SourceRange)
    case nameRef(InternedString, SourceRange)
    case forExpr(loopVariable: InternedString?, iterable: ExprID, body: ExprID, label: InternedString? = nil, range: SourceRange)
    case whileExpr(condition: ExprID, body: ExprID, label: InternedString? = nil, range: SourceRange)
    case doWhileExpr(body: ExprID, condition: ExprID, label: InternedString? = nil, range: SourceRange)
    case breakExpr(label: InternedString? = nil, range: SourceRange)
    case continueExpr(label: InternedString? = nil, range: SourceRange)
    case localDecl(name: InternedString, isMutable: Bool, typeAnnotation: TypeRefID?, initializer: ExprID?, isDelegated: Bool = false, isLateinit: Bool = false, range: SourceRange)
    case localAssign(name: InternedString, value: ExprID, range: SourceRange)
    case memberAssign(receiver: ExprID, callee: InternedString, value: ExprID, range: SourceRange)
    case safeMemberAssign(receiver: ExprID, callee: InternedString, value: ExprID, range: SourceRange)
    case indexedAssign(receiver: ExprID, indices: [ExprID], value: ExprID, range: SourceRange)
    case call(callee: ExprID, typeArgs: [TypeRefID], args: [CallArgument], range: SourceRange)
    case memberCall(receiver: ExprID, callee: InternedString, typeArgs: [TypeRefID], args: [CallArgument], range: SourceRange)
    case indexedAccess(receiver: ExprID, indices: [ExprID], range: SourceRange)
    case binary(op: BinaryOp, lhs: ExprID, rhs: ExprID, range: SourceRange)
    case whenExpr(subject: ExprID?, branches: [WhenBranch], elseExpr: ExprID?, range: SourceRange)
    case returnExpr(value: ExprID?, label: InternedString? = nil, range: SourceRange)
    case ifExpr(condition: ExprID, thenExpr: ExprID, elseExpr: ExprID?, range: SourceRange)
    case tryExpr(body: ExprID, catchClauses: [CatchClause], finallyExpr: ExprID?, range: SourceRange)
    case unaryExpr(op: UnaryOp, operand: ExprID, range: SourceRange)
    case isCheck(expr: ExprID, type: TypeRefID, negated: Bool, range: SourceRange)
    case asCast(expr: ExprID, type: TypeRefID, isSafe: Bool, range: SourceRange)
    case nullAssert(expr: ExprID, range: SourceRange)
    case safeMemberCall(receiver: ExprID, callee: InternedString, typeArgs: [TypeRefID], args: [CallArgument], range: SourceRange)
    case compoundAssign(op: CompoundAssignOp, name: InternedString, value: ExprID, range: SourceRange)
    case indexedCompoundAssign(op: CompoundAssignOp, receiver: ExprID, indices: [ExprID], value: ExprID, range: SourceRange)
    case memberCompoundAssign(op: CompoundAssignOp, receiver: ExprID, callee: InternedString, value: ExprID, range: SourceRange)
    case throwExpr(value: ExprID, range: SourceRange)
    case lambdaLiteral(params: [InternedString], body: ExprID, label: InternedString? = nil, range: SourceRange)
    case objectLiteral(superTypes: [TypeRefID], decl: DeclID?, range: SourceRange)
    case callableRef(receiver: ExprID?, member: InternedString, range: SourceRange)
    case localFunDecl(name: InternedString, receiverType: TypeRefID? = nil, valueParams: [ValueParamDecl], returnType: TypeRefID?, body: FunctionBody, isSuspend: Bool, range: SourceRange, typeParams: [TypeParamDecl] = [], isTailrec: Bool = false)
    case localNominalDecl(declID: DeclID, range: SourceRange)
    case blockExpr(statements: [ExprID], trailingExpr: ExprID?, range: SourceRange)
    case superRef(interfaceQualifier: InternedString?, label: InternedString?, SourceRange)
    case thisRef(label: InternedString?, SourceRange)
    case inExpr(lhs: ExprID, rhs: ExprID, range: SourceRange)
    case notInExpr(lhs: ExprID, rhs: ExprID, range: SourceRange)
    case destructuringDecl(names: [InternedString?], isMutable: Bool, initializer: ExprID, range: SourceRange)
    case forDestructuringExpr(
        names: [InternedString?],
        iterable: ExprID,
        body: ExprID,
        syntax: ForDestructuringSyntax,
        range: SourceRange
    )

    public var isLambdaOrCallableRef: Bool {
        switch self {
        case .lambdaLiteral, .callableRef: true
        default: false
        }
    }
}
