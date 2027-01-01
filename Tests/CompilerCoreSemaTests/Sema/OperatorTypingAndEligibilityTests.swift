@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

#if canImport(Testing)
struct OperatorEligibilityTests {
    @Test func incrementOperatorResultsUseTheDeclaredReceiverSubtype() throws {
        _ = try semaContext(from: """
        class Bad { operator fun inc(): Int = 1 }; class BadDec { operator fun dec(): Unit {} }
        open class Parent { open operator fun inc(): Parent = this }; class Child: Parent() { operator override fun inc(): Parent = this }
        class E; operator fun E.dec(): String = ""; operator fun E.inc(): E? = null
        fun <T: Any> fail(input: T) { operator fun T.inc(): Any = this }; class MemberExtension { operator fun Int.dec(): String = "" }
        class BadDefaulted { operator fun inc(x: Int = 0): Int = x }
        """, expecting: [.error("KSWIFTK-SEMA-OPERATOR-RESULT-TYPE", containing: "receiver must be a supertype of the return type", count: 8)], includeStdlib: false)
        _ = try semaContext(from: """
        open class Parent { operator fun inc(): Child = Child() }; class Child: Parent()
        class A { operator fun dec(): A = this }; class B { operator fun inc(): Nothing { while (true) {} } }
        class E; operator fun E?.inc(): E? = this; operator fun E?.dec(): E = E()
        fun <T: Any> same(input: T) { operator fun T.inc(): T = this }; open class P { open operator fun inc(): P = this }
        class Implicit: P() { override fun inc(): P = this }; class MemberExtension { operator fun String.inc(): String = this }
        class Defaulted { operator fun inc(x: Int = 0): Defaulted = this }
        """, includeStdlib: false)
    }

    @Test func explicitOperatorsRequireTheirConventionResultTypes() throws {
        let ctx = try semaContext(from: """
        class Bad {
            operator fun contains(x: Int): Int = 1
            operator fun compareTo(x: Bad): String = ""
            operator fun hasNext(): Boolean? = null
            operator fun plusAssign(x: Int): Int = 1
        }
        class N
        operator fun N.contains(x: Int): Boolean? = null
        operator fun N.compareTo(x: N) = ""
        fun local(n: N) {
            operator fun N.contains(x: String): Int = 1
        }
        fun never(): Nothing = never()
        class Bottom { operator fun contains(x: Int): Nothing = never() }
        class Generic { operator fun <T: Boolean> contains(x: T): T = x }
        typealias Bool = Boolean
        typealias Num = Int
        class Good {
            operator fun contains(x: Int): Bool = true
            operator fun compareTo(x: Good): Num = 0
            operator fun hasNext() = true
            operator fun plusAssign(x: Int): Unit {}
            operator fun set(i: Int, x: Int): Int = x
        }
        interface Contract { operator fun contains(x: Int): Boolean }
        class Inherited : Contract { override fun contains(x: Int): Nothing = never() }
        @Suppress("INAPPLICABLE_OPERATOR_MODIFIER")
        class Quiet { operator fun contains(x: Int): Int = 1 }
        """, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-OPERATOR-RESULT-TYPE", severity: .error).count == 9)
    }

    private func param(defaulted: Bool = false, variadic: Bool = false) -> ValueParamDecl {
        ValueParamDecl(
            name: InternedString(rawValue: 0),
            type: nil,
            hasDefaultValue: defaulted,
            isVararg: variadic
        )
    }

    private func issue(
        _ name: String,
        _ params: [ValueParamDecl],
        member: Bool = true,
        ext: Bool = false,
        suspended: Bool = false
    ) -> String? {
        DeclarationPositionValidator.operatorEligibilityViolation(
            name: name,
            isMember: member,
            isExtension: ext,
            isSuspend: suspended,
            valueParams: params
        )
    }

    @Test func typedEqualsOperatorsFollowAnyOverrideIdentity() throws {
        _ = try semaContext(from: """
        class Wrong { operator fun equals(other: Wrong): Boolean = true }
        class NonNull { operator fun equals(other: Any): Boolean = true }
        class MemberExtensions { operator fun String.equals(other: Any?): Boolean = true }
        open class Parent { open fun equals(other: Parent): Boolean = false }
        class Child: Parent() { operator override fun equals(other: Parent): Boolean = true }
        interface InterfaceWrong { operator fun equals(other: InterfaceWrong): Boolean }
        enum class EnumWrong { A; operator fun equals(other: EnumWrong): Boolean = false }
        """, expecting: [
            .error("KSWIFTK-SEMA-OPERATOR-EQUALS-OVERRIDE", containing: "must override 'equals()' in Any", count: 6),
        ], includeStdlib: false)
        _ = try semaContext(from: """
        typealias Alias = Any?
        class Regular {
            operator override fun equals(other: Alias): Boolean = true
            override fun hashCode(): Int = 0
        }
        open class Parent { override fun equals(other: Any?): Boolean = false }
        class Child: Parent() { operator override fun equals(other: Any?): Boolean = true }
        class Overload { fun equals(other: Overload): Boolean = true }
        class Bottom { operator override fun equals(other: Any?): Nothing { while (true) {} } }
        interface Face { operator override fun equals(other: Any?): Boolean }
        class Suppressed {
            @Suppress("INAPPLICABLE_OPERATOR_MODIFIER")
            operator fun equals(other: Suppressed): Boolean = true
        }
        """, includeStdlib: false)
    }

    @Test func receiverChecksPrecedeParameterRules() {
        #expect(issue("plus", [], member: false) == "must be a member or an extension function")
        #expect(issue("plus", [param()], member: false, ext: true) == nil)
        #expect(issue("equals", [], member: false, ext: true) == "must be a member function")
        #expect(issue("equals", []) == "must override 'equals()' in Any")
        #expect(issue("equals", [param()]) == nil)
    }

    @Test func indexedSetChecksOnlyFinalParameterAfterMinimumArity() {
        let variadic = param(variadic: true)
        #expect(issue("set", [variadic]) == "must have at least 2 value parameters")
        #expect(issue("set", [variadic, param()]) == nil)
        #expect(issue("set", [param(), variadic]) == "last parameter must not have a default value or be a vararg")
        #expect(issue("get", []) == "must have at least 1 value parameter")
        #expect(issue("get", [variadic]) == nil)
    }

    @Test func delegateShapePrecedesArityAndSuspension() {
        let variadic = param(variadic: true)
        let defaulted = param(defaulted: true)
        #expect(issue("getValue", [variadic, defaulted], suspended: true) == "must not have varargs")
        #expect(issue("getValue", [defaulted, variadic]) == "must not have parameters with default values")
        #expect(issue("setValue", [param(defaulted: true, variadic: true)]) == "must not have parameters with default values")
        #expect(issue("setValue", [param(), param()], suspended: true) == "must have at least 3 value parameters")
        #expect(issue("getValue", [param(), param(), param()]) == "must have at most 2 value parameters")
        #expect(issue("provideDelegate", [param()]) == "must have exactly 2 value parameters")
        #expect(issue("provideDelegate", [param(), param()], suspended: true) == "must not be suspend")
        #expect(issue("setValue", [param(), param(), param()]) == nil)
        #expect(issue("setValue", [param(), param(), param(), param()]) == "must have at most 3 value parameters")
    }

    @Test func binaryArityPrecedesShapeAndComponentSuffixRemainsNumeric() {
        #expect(issue("contains", [param(variadic: true), param()]) == "must have a single value parameter")
        #expect(issue("component01", [param()]) == "must have no value parameters")
        #expect(issue("component0", []) == nil)
        #expect(!DeclarationPositionValidator.isLegalOperatorName("component"))
        #expect(!DeclarationPositionValidator.isLegalOperatorName("component1x"))
        #expect(issue("invoke", [param(variadic: true)]) == nil)
    }
}
#endif

@Suite
struct OperatorTypeResolutionTests {}

extension OperatorTypeResolutionTests {
    @Test
    func allowsCharOffsetsAndNullableStringConcatenation() throws {
        _ = try semaContext(from: """
        class Holder(var char: Char)
        class CharSlots {
            operator fun get(index: Int): Char = 'a'
            operator fun set(index: Int, value: Char) {}
        }
        fun test(holder: Holder, chars: CharSlots, value: String?) {
            var char = holder.char
            var text = value
            char += 2
            holder.char -= 2
            chars[0] += 2
            text += char
        }
        fun condition(left: Holder, right: Holder, flag: Boolean): Boolean =
            (left === right && flag) || left !== right
        """, includeStdlib: false)
    }

    @Test
    func reportsCharCompoundAssignmentAtTheAssignmentRange() throws {
        let ctx = try semaContext(from: """
        fun test() {
            var ch = 'a'
            ch *= 2
        }
        """,
            expecting: [.error("KSWIFTK-SEMA-0002", containing: "No viable builtin Char operator for compound assignment.")],
            includeStdlib: false
        )

        let diagnostic = try #require(ctx.errorDiagnostics.first)
        let range = try #require(diagnostic.primaryRange)
        #expect(ctx.sourceManager.slice(range) == "ch *= 2")
    }

    @Test
    func distinguishesBinaryCharResultsFromCompoundWriteBack() {
        let sema = makeSemaModule().ctx
        let types = sema.types
        for (op, rhs) in [(BinaryOp.subtract, types.charType), (.add, types.stringType), (.add, types.nothingType)] {
            #expect(!BuiltinCompoundAssignmentPolicy.invalidCharArithmetic(op: op, lhs: types.charType, rhs: rhs, types: types))
            #expect(BuiltinCompoundAssignmentPolicy.availability(op: op, lhs: types.charType, rhs: rhs, sema: sema) == .invalidChar)
        }
        let nullableChar = types.makeNullable(types.charType)
        #expect(BuiltinCompoundAssignmentPolicy.invalidCharArithmetic(op: .add, lhs: nullableChar, rhs: types.intType, types: types))
        #expect(BuiltinCompoundAssignmentPolicy.availability(op: .add, lhs: nullableChar, rhs: types.intType, sema: sema) == .invalidChar)
    }

    @Test
    func checksSignednessOfResolvedPrimitiveUpperBounds() {
        let (sema, _, types, interner) = makeSemaModule()
        let name = interner.intern("T")
        let parameter = sema.symbols.define(kind: .typeParameter, name: name, fqName: [name], declSite: nil, visibility: .internal)
        let rhs = types.make(.typeParam(TypeParamType(symbol: parameter)))

        sema.symbols.setTypeParameterUpperBounds([types.uintType], for: parameter)
        #expect(BuiltinCompoundAssignmentPolicy.availability(op: .add, lhs: types.intType, rhs: types.uintType, sema: sema) == .allowed)
        #expect(BuiltinCompoundAssignmentPolicy.availability(op: .add, lhs: types.intType, rhs: rhs, sema: sema) == .unavailable)
        #expect(BuiltinCompoundAssignmentPolicy.availability(op: .add, lhs: types.uintType, rhs: rhs, sema: sema) == .allowed)

        sema.symbols.setTypeParameterUpperBounds([types.intType], for: parameter)
        #expect(BuiltinCompoundAssignmentPolicy.availability(op: .subtract, lhs: types.charType, rhs: rhs, sema: sema) == .allowed)
        #expect(BuiltinCompoundAssignmentPolicy.availability(op: .subtract, lhs: types.uintType, rhs: rhs, sema: sema) == .unavailable)
    }
}

#if canImport(Testing)
extension OperatorTypeResolutionTests {
    @Test("Production Sema: bare literal index adapts to the get(Long) parameter")
    func semaGetLongIndex() throws {
        let ctx = try semaContext(from: """
        class Buf {
            operator fun get(position: Long): Byte = 0
        }
        fun f(b: Buf) {
            val x = b[0]
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let access = try #require(firstExprID(in: ast) { _, expr in
            if case .indexedAccess = expr { return true }
            return false
        })
        guard case let .indexedAccess(_, indices, _) = ast.arena.expr(access) else {
            Issue.record("Expected indexed access")
            return
        }
        let literal = try #require(indices.first)
        #expect(sema.bindings.exprType(for: literal) == sema.types.longType)
    }

    @Test("Production Sema: multi-index position adapts only the in-range narrowing parameter")
    func semaGetMultiIndexPosition() throws {
        let ctx = try semaContext(from: """
        class Grid {
            operator fun get(row: Int, column: Long): Byte = 0
        }
        fun f(g: Grid) {
            val x = g[0, 1]
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let access = try #require(firstExprID(in: ast) { _, expr in
            if case .indexedAccess = expr { return true }
            return false
        })
        guard case let .indexedAccess(_, indices, _) = ast.arena.expr(access), indices.count == 2 else {
            Issue.record("Expected two-index access")
            return
        }
        #expect(sema.bindings.exprType(for: indices[0]) == sema.types.intType)
        #expect(sema.bindings.exprType(for: indices[1]) == sema.types.longType)
    }

    @Test("Production Sema: bare literal index and value adapt to the set(Long, Byte) parameters")
    func semaSetLongIndexByteValue() throws {
        let ctx = try semaContext(from: """
        class Box {
            operator fun set(position: Long, value: Byte) {}
        }
        fun f(b: Box) {
            b[0] = 7
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let assignment = try #require(firstExprID(in: ast) { _, expr in
            if case .indexedAssign = expr { return true }
            return false
        })
        guard case let .indexedAssign(_, indices, value, _) = ast.arena.expr(assignment) else {
            Issue.record("Expected indexed assignment")
            return
        }
        let literal = try #require(indices.first)
        #expect(sema.bindings.exprType(for: literal) == sema.types.longType)
        #expect(sema.bindings.exprType(for: value) == sema.types.byteType)
    }

    @Test("Production Sema: overloads leave the literal at Int and resolve the Int candidate")
    func semaOverloadedCandidatesDoNotAdapt() throws {
        let ctx = try semaContext(from: """
        class Pair {
            operator fun get(position: Long): Byte = 0
            operator fun get(position: Int): Int = 0
        }
        fun f(p: Pair) {
            val x = p[0]
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let access = try #require(firstExprID(in: ast) { _, expr in
            if case .indexedAccess = expr { return true }
            return false
        })
        guard case let .indexedAccess(_, indices, _) = ast.arena.expr(access) else {
            Issue.record("Expected indexed access")
            return
        }
        let literal = try #require(indices.first)
        #expect(sema.bindings.exprType(for: literal) == sema.types.intType)
        let chosen = try #require(sema.bindings.callBinding(for: access)?.chosenCallee)
        let signature = try #require(sema.symbols.functionSignature(for: chosen))
        #expect(signature.parameterTypes == [sema.types.intType])
    }

    @Test("Production Sema: literal written through an unchecked Array view keeps the source element type")
    func semaUncheckedCastViewAssignment() throws {
        let ctx = try semaContext(from: """
        package kotlin

        fun assign(bytes: Array<Byte>, longs: Array<Long>, doubles: Array<Double>) {
            (bytes as Array<Any?>)[0] = 7
            (longs as Array<Any?>)[0] = 7
            (doubles as Array<Any?>)[0] = 7
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var assignments: [(String, ExprID)] = []
        for expr in ast.arena.exprs {
            guard case let .indexedAssign(receiver, _, value, _) = expr,
                  case let .asCast(operand, _, _, _) = ast.arena.expr(receiver),
                  case let .nameRef(name, _) = ast.arena.expr(operand)
            else { continue }
            assignments.append((ctx.interner.resolve(name), value))
        }
        #expect(assignments.count == 3)
        let expectations: [(String, TypeID)] = [
            ("bytes", sema.types.byteType),
            ("longs", sema.types.longType),
            ("doubles", sema.types.intType),
        ]
        for (name, expectedType) in expectations {
            let entry = try #require(assignments.first { $0.0 == name })
            #expect(sema.bindings.exprType(for: entry.1) == expectedType, "\(name)")
        }
    }
}
#endif

#if canImport(Testing)
extension OperatorTypeResolutionTests {

    @Test
    func minimalSemaUserExtensionWinsAndPrimitiveFallbackRemains() throws {
        _ = try semaContext(from: """
        fun Long.floorDiv(value: Int): String = "user"

        fun probe() {
            val user: String = 7L.floorDiv(3)
            val fallback: Long = 7L.floorDiv(3L)
        }
        """, includeStdlib: false)
    }
}
#endif

extension OperatorTypeResolutionTests {
    @Test
    func namedRangeInfixTokensUseInfixDeclarationsWithoutRequiringOperator() throws {
        _ = try semaContext(from: """
        class Counter {
            infix fun step(amount: Int): Counter = this
            operator fun plus(amount: Int): Counter = this
        }

        class Other
        infix fun Other.downTo(amount: Int): Other = this

        fun mixed(value: Counter): Counter = (value step 3) + 1
        fun dotted(value: Counter): Counter = value.step(amount = 3)
        fun extensionCall(value: Other): Other = value downTo 2
        fun compare(a: Int, b: Int): Boolean = a < b && a <= b || a > b || a >= b
        fun calculate(a: Int, b: Int): Int = (a + b) - (a * b) / b % a
        """, includeStdlib: false)
    }

    @Test(arguments: [
        "class Counter { fun step(amount: Int): Int = amount }; fun check(x: Counter): Int = x step 3",
        "class Counter { infix fun plus(amount: Int): Int = amount }; fun check(x: Counter): Int = x + 3",
    ])
    func namedInfixAndTrueOperatorCallsKeepDistinctModifierRequirements(source: String) throws {
        _ = try semaContext(from: source, expecting: [.error("KSWIFTK-SEMA-0002")], includeStdlib: false)
    }
}

@Suite
struct IncrementDecrementInferenceTests {
    @Test
    func builtinIncrementUsesReceiverTypeAndStatementContinues() throws {
        let ctx = try semaContext(from: """
        fun update(start: Int): Int {
            var counter = start
            counter--
            counter += 1
            return ++counter
        }
        """, includeStdlib: false)

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let updates = allExprIDs(in: ast, path: ctx.options.inputs[0], ctx: ctx) { id, _ in
            ast.arena.isIncrementDecrement(id)
        }
        #expect(updates.count == 2)
        for id in updates {
            let expected = ast.arena.incrementDecrementReturnsValue(id) ? sema.types.intType : sema.types.unitType
            #expect(sema.bindings.exprType(for: id) == expected)
        }
    }

    @Test
    func customOperatorUsesResultTypeInPrefixAndUnitInStatement() throws {
        let ctx = try semaContext(from: """
        interface Counter
        class Updated : Counter
        operator fun Counter.inc(): Updated = Updated()
        operator fun Counter.dec(): Updated = Updated()

        fun update(start: Counter): Counter {
            var counter = start
            counter--
            return ++counter
        }
        """, includeStdlib: false)

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let updates = allExprIDs(in: ast, path: ctx.options.inputs[0], ctx: ctx) { id, _ in
            ast.arena.isIncrementDecrement(id)
        }
        #expect(updates.count == 2)
        for id in updates {
            let operatorCall = try #require(sema.bindings.callBinding(for: id))
            let signature = try #require(sema.symbols.functionSignature(for: operatorCall.chosenCallee))
            let expected = ast.arena.incrementDecrementReturnsValue(id) ? signature.returnType : sema.types.unitType
            #expect(sema.bindings.exprType(for: id) == expected)
        }
    }

    @Test
    func immutableBuiltinAndValidCustomOperatorReportReassignment() throws {
        _ = try semaContext(from: """
        class Counter
        operator fun Counter.inc(): Counter = Counter()

        fun builtin(input: Int) {
            input++
        }

        fun custom(input: Counter) {
            ++input
        }
        """, expecting: [
            .error("KSWIFTK-SEMA-0014", containing: "Val cannot be reassigned.", count: 2),
        ], includeStdlib: false)
    }

    @Test
    func operatorDiagnosticsPrecedeImmutableReassignment() throws {
        _ = try semaContext(from: """
        class Missing
        class Incompatible
        operator fun Incompatible.dec(): Int = 0

        fun missing(input: Missing) {
            ++input
        }

        fun incompatible(input: Incompatible) {
            input--
        }
        """, expecting: [
            .error("KSWIFTK-SEMA-OPERATOR-RESULT-TYPE", containing: "receiver must be a supertype of the return type"),
            .error("KSWIFTK-SEMA-0002", containing: "No viable overload found for operator 'inc'."),
            .error("KSWIFTK-SEMA-0303", containing: "Operator 'dec' result type must be assignable"),
        ], includeStdlib: false)
    }
}
