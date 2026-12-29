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

@Suite
struct LateinitIsInitializedLeanTests {
    @Test
    func lateinitQueryPreservesBoundedOwnerLookup() {
        let owner = UInt64(UInt32.max)
        for count in [0, 1, 2] {
            var visited: [[UInt64]] = []
            let decision = LeanParser.lateinitIsInitializedDecision(
                literal: true, file: FileID(rawValue: Int32.min),
                enclosingClass: SymbolID(rawValue: 7), symbolCount: count
            ) { query, id in
                visited.append([UInt64(query.rawValue), id])
                switch query {
                case .isUnbound: return 0
                case .propertyFlags: return 3
                case .owner: return owner
                case .parent: return owner
                default:
                    Issue.record("Unexpected query")
                    return 0
                }
            }
            #expect(decision == (count == 2 ? .accept : .inaccessibleBackingField))
            let initial: [[UInt64]] = [[1, 0], [2, 0], [3, 0]]
            #expect(visited == (count == 0 ? initial : initial + [[5, 7]]))
        }
    }

    @Test func rejectsMemberLateinitWithoutNonNullGenericBound() throws {
        _ = try semaContext(from: """
        class Unbounded<T> { lateinit var value: T }
        class NullableBound<T: Any?> { lateinit var value: T }
        class Chain<U, T: U> { lateinit var value: T }
        class ExplicitNullable<T: Any> { lateinit var value: T? }
        """, expecting: [
            .error("KSWIFTK-SEMA-LATEINIT", containing: "property type must be non-null", count: 4),
        ], includeStdlib: false)
    }

    @Test func permitsMemberLateinitWithNonNullGenericBound() throws {
        _ = try semaContext(from: """
        interface Marker
        interface Another
        class Bound<T: Any> { lateinit var value: T }
        class NominalBound<T: Marker> { lateinit var value: T }
        class Multi<T> where T: Marker?, T: Another { lateinit var value: T }
        class Chain<U: Any, T: U> { lateinit var value: T }
        class Concrete { lateinit var value: String }
        fun <T: Any> local(input: T): T { lateinit var value: T; value = input; return value }
        """, includeStdlib: false)
    }

    @Test func acceptsSameFileAndEnclosingClass() throws {
        _ = try semaContext(from: """
        package flags

        lateinit var top: String
        fun topReady(): Boolean = ::top.isInitialized

        class Owner {
            lateinit var text: String
            inner class Nested {
                fun ready(other: Owner): Boolean = other::text.isInitialized
            }
        }
        """, includeStdlib: false)
    }

    @Test func rejectsBackingFieldsOutsideTheirFileOrEnclosingClass() throws {
        _ = try semaContext(
            from: [
                """
                package flags
                lateinit var top: String
                class Owner { lateinit var text: String }
                """,
                """
                package flags
                fun topReady(): Boolean = ::top.isInitialized
                fun memberReady(owner: Owner): Boolean = owner::text.isInitialized
                """,
            ],
            expecting: [
                .error("KSWIFTK-SEMA-LATEINIT", containing: "backing field of 'top' is not accessible"),
                .error("KSWIFTK-SEMA-LATEINIT", containing: "backing field of 'text' is not accessible"),
            ],
            includeStdlib: false
        )
    }

    @Test func rejectsDelegatedLateinitPropertiesButKeepsOrdinaryDelegation() throws {
        let delegate = """
        import kotlin.reflect.KProperty
        class Delegate {
            operator fun getValue(thisRef: Any?, property: KProperty<*>): String = ""
            operator fun setValue(thisRef: Any?, property: KProperty<*>, value: String) {}
        }
        """
        _ = try semaContext(from: delegate + """

        lateinit var top: String by Delegate()
        class Owner {
            lateinit var item: String by Delegate()
        }
        """, expecting: [
            .error("KSWIFTK-SEMA-LATEINIT", containing: "not allowed on delegated properties", count: 2),
        ], includeStdlib: false)

        _ = try semaContext(from: delegate + """

        var top: String by Delegate()
        class Owner {
            var item: String by Delegate()
            lateinit var text: String
        }
        """, includeStdlib: false)
    }

    @Test func distinguishesValueAndNonLateinitLiteralDiagnostics() throws {
        _ = try semaContext(
            from: """
            import kotlin.reflect.KProperty0

            val top = "ready"
            fun checkLiteral(): Boolean = ::top.isInitialized
            fun checkValue(property: KProperty0<*>): Boolean = property.isInitialized
            """,
            expecting: [
                .error("KSWIFTK-SEMA-LATEINIT", containing: "only available on lateinit property references"),
                .error("KSWIFTK-SEMA-LATEINIT", containing: "only available on property literals"),
            ],
            includeStdlib: false
        )
    }

    @Test func rejectsDirectLateinitValueClassPropertiesWithoutRejectingReferenceOrGenericStorage() throws {
        let marker = """
        package kotlin.jvm
        annotation class JvmInline
        """
        _ = try semaContext(from: [marker, """
        import kotlin.jvm.JvmInline
        @JvmInline value class Word(val value: Int)
        @JvmInline value class Label(val value: String)
        lateinit var top: Word
        class Owner { lateinit var item: Label }
        typealias Alias = Word
        class Aliased { lateinit var item: Alias }
        lateinit var nullable: Word?
        """], expecting: [
            .error("KSWIFTK-SEMA-LATEINIT", containing: "property types that are value classes", count: 4),
            .error("KSWIFTK-SEMA-LATEINIT", containing: "property type must be non-null"),
        ], includeStdlib: false)
        _ = try semaContext(from: [marker, """
        import kotlin.jvm.JvmInline
        @JvmInline value class Word(val value: Int)
        class Box(val value: Word)
        lateinit var top: Box
        class Owner<T: Any> { lateinit var item: T }
        class Normal { lateinit var item: String }
        class Generic<T: Word> { lateinit var item: T }
        """], includeStdlib: false)
    }

    @Test func preservesOrdinaryMemberResolution() throws {
        _ = try semaContext(from: """
        class Status {
            fun isInitialized(): Int = 1
            fun isInitialized(value: Int): Int = value
        }

        fun noArguments(status: Status): Int = status.isInitialized()
        fun oneArgument(status: Status): Int = status.isInitialized(2)
        """, includeStdlib: false)
    }

    @Test func rejectsCustomLateinitAccessorsButKeepsVisibilityOnlySetters() throws {
        _ = try semaContext(from: """
        lateinit var top: String
            get() = "x"
            set(value) {}
        class Read {
            lateinit var x: String
                get() = "x"
        }
        class Write {
            lateinit var x: String
                set(value) { field = value }
        }
        class Both {
            lateinit var x: String
                get() = "x"
                set(value) {}
        }
        """, expecting: [
            .error("KSWIFTK-SEMA-LATEINIT", containing: "custom getter or setter", count: 4),
        ], includeStdlib: false)

        _ = try semaContext(from: """
        lateinit var top: String
        class Plain {
            lateinit var x: String
                private set
            fun assign(input: String) { x = input }
        }
        open class Protected {
            lateinit var x: String
                protected set
        }
        """, includeStdlib: false)
    }

    @Test func defersUnboundReferencesToOrdinaryExtensionLookup() throws {
        _ = try semaContext(from: """
        import kotlin.reflect.KProperty1

        class Owner { lateinit var text: String }
        val KProperty1<Owner, String>.isInitialized: Int get() = 7
        fun ready(): Int = Owner::text.isInitialized
        """, includeStdlib: false)
    }


    @Test func rejectsAbstractLateinitButKeepsConcreteOverrides() throws {
        let ctx = try semaContext(from: """
        abstract class Bad { abstract lateinit var text: String }
        interface BadI { lateinit var text: String }
        abstract class BadJ : BadI { abstract override lateinit var text: String }
        enum class BadE { A { override lateinit var text: String }; abstract lateinit var text: String }
        """, expecting: [.error("KSWIFTK-SEMA-0418", atLeast: true)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.filter { $0.code == "KSWIFTK-SEMA-0418" }.count == 4)

        _ = try semaContext(from: """
        abstract class Base { abstract var text: String; lateinit var state: String }
        class Good : Base() { override lateinit var text: String }
        interface I { var text: String }
        class J : I { override lateinit var text: String }
        enum class GoodE { A { override lateinit var text: String }; abstract var text: String }
        lateinit var top: String
        fun local() { lateinit var text: String; text = "ok" }
        """, includeStdlib: false)
    }
}
