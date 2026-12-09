@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct AccessorBackingFieldLeanTests {
    private let arena = ASTArena()
    private let interner = StringInterner()
    private let diagnostics = DiagnosticEngine()
    private let range = SourceRange(
        start: SourceLocation(file: FileID(rawValue: 0), offset: 0),
        end: SourceLocation(file: FileID(rawValue: 0), offset: 1)
    )

    private var validator: DeclarationPositionValidator {
        DeclarationPositionValidator(astArena: arena, interner: interner, diagnostics: diagnostics)
    }

    private func fieldRead() -> ExprID {
        arena.appendExpr(.nameRef(interner.intern("field"), range))
    }

    private func expectLookups(
        in body: FunctionBody, accepting target: ExprID? = nil, _ expected: [ExprID]
    ) {
        let accessor = PropertyAccessorDecl(range: range, kind: .getter, body: body)
        var lookups: [ExprID] = []
        let found = validator.accessorUsesBackingField(accessor) { id in
            lookups.append(id)
            return id == target
        }
        #expect(found == (target != nil))
        #expect(lookups == expected)
        #expect(!diagnostics.hasError)
    }

    @Test
    func writesConsultBindingBeforeTheirValueAndShortCircuit() {
        let field = interner.intern("field")
        let read = fieldRead()
        let assignment = arena.appendExpr(.localAssign(name: field, value: read, range: range))
        let compound = arena.appendExpr(.compoundAssign(op: .plusAssign, name: field, value: assignment, range: range))
        let unrelated = arena.appendExpr(.localAssign(name: interner.intern("other"), value: compound, range: range))
        let otherRead = fieldRead()
        let body = FunctionBody.block([unrelated, otherRead], range)
        expectLookups(in: body, accepting: compound, [compound])
        expectLookups(in: body, accepting: assignment, [compound, assignment])
        expectLookups(in: body, accepting: read, [compound, assignment, read])
        expectLookups(in: body, [compound, assignment, read, otherRead])
    }

    @Test
    func visitsWhenBranchesAndLoopChildrenInOrder() {
        let subject = fieldRead()
        let firstCondition = fieldRead()
        let secondCondition = fieldRead()
        let guardID = fieldRead()
        let body = fieldRead()
        let condition = fieldRead()
        let loop = arena.appendExpr(.doWhileExpr(body: body, condition: condition, range: range))
        let otherBody = fieldRead()
        let otherwise = fieldRead()
        let branches = [
            WhenBranch(conditions: [firstCondition, secondCondition], guard: guardID, body: loop, range: range),
            WhenBranch(conditions: [], body: otherBody, range: range),
        ]
        let root = arena.appendExpr(.whenExpr(subject: subject, branches: branches, elseExpr: otherwise, range: range))
        let beforeSecondBranch = [subject, firstCondition, secondCondition, guardID, body, condition]
        expectLookups(in: .expr(root, range), accepting: condition, beforeSecondBranch)
        expectLookups(in: .expr(root, range), beforeSecondBranch + [otherBody, otherwise])
    }

    @Test
    func visitsReceiverIndicesValueAndTrailingExpressionOnce() {
        let receiver = fieldRead()
        let index = fieldRead()
        let value = fieldRead()
        let assignment = arena.appendExpr(.indexedAssign(receiver: receiver, indices: [.invalid, index], value: value, range: range))
        let trailing = fieldRead()
        let block = arena.appendExpr(.blockExpr(statements: [assignment, index], trailingExpr: trailing, range: range))
        expectLookups(in: .block([.invalid, block, trailing], range), [receiver, index, value, trailing])
        expectLookups(in: .unit, [])
        #expect(!validator.accessorUsesBackingField(nil))
    }

    @Test
    func followsLocalFunctionAndLambdaBodies() {
        let localRead = fieldRead()
        let function = arena.appendExpr(.localFunDecl(
            name: interner.intern("f"), valueParams: [], returnType: nil,
            body: .expr(localRead, range), isSuspend: false, range: range
        ))
        let lambdaRead = fieldRead()
        let lambda = arena.appendExpr(.lambdaLiteral(params: [], body: lambdaRead, range: range))
        expectLookups(in: .block([function, lambda], range), accepting: lambdaRead, [localRead, lambdaRead])
    }

    @Test
    func ignoresNestedNominalFieldsAndHonorsResolvedShadowing() throws {
        _ = try semaContext(from: """
        val computed: Int
            get() {
                class Local {
                    val inner: Int = 1
                        get() = field
                }
                val nested = object {
                    val inner: Int = 2
                        get() = field
                }
                return 3
            }

        class Reader {
            val first = computed
            val computed: Int
                get() {
                    val field = 4
                    return field
                }
        }
        """, includeStdlib: false)
    }
}
