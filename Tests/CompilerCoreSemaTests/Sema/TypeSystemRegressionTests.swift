@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct DisjointEqualityTypeTests {
    @Test func receiverFunctionCallResultUsesReturnTypeInEquality() throws {
        let ctx = try semaContext(
            from: """
        fun box(): String {
            val f: Int.(Int) -> String = { "15" }
            return if ("15" == 5.f(10)) "OK" else "FAIL"
        }

        fun smartCasted(value: Any): Boolean {
            if (value is Int) return value == "text"
            return false
        }

        fun directComparison(value: Int) = value == "text"
        """,
            expecting: [.anySeverity("KSWIFTK-SEMA-0471", atLeast: true)],
            includeStdlib: false
        )

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 1 && errors.first?.code == "KSWIFTK-SEMA-0471",
            "Only the unrelated direct Int/String comparison should be rejected: \(errors)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let invocationIndex = try #require(ast.arena.exprs.enumerated().first { _, expr in
            guard case let .memberCall(_, name, _, args, _) = expr,
                  args.count == 1
            else { return false }
            return ctx.interner.resolve(name) == "f"
        }?.offset)
        let invocation = ExprID(rawValue: Int32(invocationIndex))
        #expect(sema.bindings.exprType(for: invocation) == sema.types.stringType)
        #expect(sema.bindings.callableValueCallBinding(for: invocation) != nil)
        #expect(sema.bindings.identifierSymbol(for: invocation) != nil,
            "Capture analysis must retain the receiver-function value's symbol on its call")
    }

    @Test func matchesKotlinBuiltinEqualityCompatibility() throws {
        let sources = [
            """
            package invalid
            class Custom
            fun compareRange(range: LongRange) = range == "x"
            fun nullable(first: String?, second: Int?) = first == second
            fun numeric(first: Int, second: Long) = first != second
            fun nullableNumeric(first: Long?, second: Int?) = first == second
            fun custom(first: Custom, second: String) = first == second
            fun explicitCast(value: Any, text: String) = (value as Int) == text
            """,
            """
            package valid
            class First
            class Second
            fun classes(first: First, second: Second) = first == second
            fun nullableClasses(first: First?, second: Second?) = first != second
            open class Base
            class Derived : Base()
            fun related(base: Base, derived: Derived) = base == derived
            fun erased(any: Any, text: String) = any == text
            fun nullable(any: Any?, text: String?) = any == text
            fun same(first: String?, second: String?) = first == second
            fun nullLiteral(text: String?) = text == null
            fun nullLeft(text: String?) = null == text
            fun nullableRelated(base: Base?, derived: Derived?) = base == derived
            interface Marker
            class Plain
            fun interfaceFinal(marker: Marker, plain: Plain) = marker == plain
            class Other
            fun openFinal(base: Base, other: Other) = base == other
            fun ranges(first: IntRange, second: LongRange) = first == second
            fun rangeExpression(range: LongRange): Boolean {
                val same = 2L..11L
                return range == same
            }
            fun <T> generic(value: T, number: Int) = value == number
            fun <T : Any> nonNullGeneric(value: T, number: Int) = value == number
            fun comparable(text: String, other: Comparable<Int>) = text == other
            fun comparableNumber(number: Int, other: Comparable<String>) = number == other
            fun narrowed(value: Any, text: String): Boolean {
                if (value is Int) return value == text
                return false
            }
            """,
        ]
        let ctx = try semaContext(from: sources, expecting: [.anySeverity("KSWIFTK-SEMA-0471", atLeast: true)], includeStdlib: true)

        let invalid = diagnosticsForPath(ctx.inputPath(), in: ctx)
        #expect(invalid.filter { $0.code == "KSWIFTK-SEMA-0471" }.count == 6)
        let valid = diagnosticsForPath(ctx.inputPath(1), in: ctx)
        #expect(valid.isEmpty, "Compatible equality operands should remain accepted: \(valid)")
    }

    @Test func zeroArgumentCollectionFactoryRequiresInferenceEvidence() throws {
        let source = """
        fun badEmptyList(values: List<Int>) = values == emptyList()
        fun badEmptyListOnLeft(values: List<Int>) = emptyList() == values
        fun badListOf(values: List<Int>) = values == listOf()
        fun badEmptySet(values: Set<Int>) = values == emptySet()
        fun badMutableListOf(values: MutableList<Int>) = values == mutableListOf()
        fun badEmptyMap(values: Map<Int, String>) = values == emptyMap()
        fun badNotEqual(values: List<Int>) = values != emptyList()
        fun badIdentity(values: List<Int>) = values === emptyList()
        fun badIdentityOnLeft(values: List<Int>) = emptyList() === values
        fun explicit(values: List<Int>) = values == emptyList<Int>()
        fun contextualList(): List<Int> = emptyList()
        fun contextualSet(): Set<Int> = emptySet()
        fun contextualMap(): Map<Int, String> = emptyMap()
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-INFER", atLeast: true)], includeStdlib: true)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 9, "Only untyped equality operands should be rejected: \(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-INFER" }, "Got: \(errors)")
    }

    @Test func lambdaEqualityUsesParameterTypesBeforeSmartCasting() throws {
        let sources = [
            """
            package valid
            fun lambdas() {
                val explicitEqual: (Any) -> Boolean = { value ->
                    if (value is Int) value == "a" else false
                }
                val explicitNotEqual: (Any) -> Boolean = { value ->
                    if (value is Int) "a" != value else false
                }
                val implicitEqual: (Any) -> Boolean = {
                    if (it is Int) it == "a" else false
                }
                val implicitNotEqual: (Any) -> Boolean = {
                    if (it is Int) "a" != it else false
                }
            }
            """,
            """
            package invalid
            fun lambdas() {
                val explicit: (Int) -> Boolean = { value -> value == "a" }
                val implicit: (Int) -> Boolean = { "a" != it }
                val annotated = { value: Int -> value == "a" }
                val cast: (Any) -> Boolean = { (it as Int) != "a" }
            }
            """,
        ]
        let ctx = try semaContext(from: sources, expecting: [.anySeverity("KSWIFTK-SEMA-0471", atLeast: true)], includeStdlib: true)

        let valid = diagnosticsForPath(ctx.inputPath(), in: ctx)
        #expect(valid.isEmpty, "Smart-cast lambda parameters should use their declared types: \(valid)")
        let invalid = diagnosticsForPath(ctx.inputPath(1), in: ctx)
        #expect(invalid.filter { $0.code == "KSWIFTK-SEMA-0471" }.count == 4)
    }

    @Test func rangeOperandsUseSourceLevelTypes() throws {
        let sources = [
            """
            package valid
            fun longRanges(): Boolean {
                val constructed = LongRange(2L, 11L)
                val literal = 2L..11L
                return constructed == literal && literal == constructed &&
                    constructed != (2L..12L) && literal == (2L..11L)
            }
            fun intRange(range: IntRange) = range == (1..2)
            fun charRange(range: CharRange) = range == ('a'..'z')
            fun uintRange(range: UIntRange) = range == (1u..2u)
            fun ulongRange(range: ULongRange) = range == (1uL..2uL)
            fun floatingRange(range: ClosedFloatingPointRange<Double>): Boolean {
                val literal = 1.0..2.0
                return range == literal && literal == range
            }
            """,
            """
            package invalid
            fun longRange() = (1L..2L) == 1L
            fun intRange() = (1..2) == 1
            fun charRange() = ('a'..'z') == 'a'
            fun uintRange() = (1u..2u) == 1u
            fun ulongRange() = (1uL..2uL) == 1uL
            fun floatingRange() = (1.0..2.0) == 1.0
            """,
        ]
        let ctx = try semaContext(from: sources, expecting: [.anySeverity("KSWIFTK-SEMA-0471", atLeast: true)], includeStdlib: true)

        let valid = diagnosticsForPath(ctx.inputPath(), in: ctx)
        #expect(valid.isEmpty, "Range operands should use their source-level types: \(valid)")
        let invalid = diagnosticsForPath(ctx.inputPath(1), in: ctx)
        #expect(invalid.filter { $0.code == "KSWIFTK-SEMA-0471" }.count == 6)
    }
}

extension ConstPropertyEvaluationTests {
    @Test(arguments: ["7 / 0", "7 % 0", "7L / 0", "7 % 0L"])
    func rejectsIntegerConstantDivisionAndRemainderByZero(expression: String) throws {
        _ = try semaContext(
            from: "const val VALUE = \(expression)",
            expecting: [.error("KSWIFTK-SEMA-0083", containing: "must be a compile-time constant expression")],
            includeStdlib: false
        )
    }
}

@Suite
struct DeclaringSingletonSelfReferenceTests {
    @Test(arguments: [false, true])
    func anonymousObjectMemberCanCallItsDeclaringSingleton(usesPropertyInitializer: Bool) throws {
        TestStdlibCache.shared.prepare()
        let singleton = usesPropertyInitializer
            ? """
              object Test {
                  val fn: IFn = object : IFn {
                      override fun invoke(): String = Test.ok()
                  }
                  fun ok() = "OK"
              }
              """
            : """
              abstract class Base(val fn: IFn)
              object Test : Base(object : IFn {
                  override fun invoke(): String = Test.ok()
              }) {
                  fun ok() = "OK"
              }
              """
        let source = """
        interface IFn { operator fun invoke(): String }
        \(singleton)
        fun box(): String = Test.fn()
        fun main() { println(box()) }
        """
        let ctx = try semaContext(from: source, allowDefaultStdlibLibrary: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(memberCallExprIDs(
            named: "ok", in: ast, interner: ctx.interner
        ).first)
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        #expect(sema.symbols.symbol(chosen)?.fqName.map(ctx.interner.resolve) == ["Test", "ok"])
    }
}

extension ReifiedEnumValuesTests {
    @Test
    func infersEnumValuesFromExpectedArrayAndStoresTypeArgument() throws {
        let ctx = try makeExpectedEnumValuesContext(sources: ["""
        enum class E { A, B }
        inline fun <reified T : Enum<T>> enumArray(): Array<T> = enumValues()
        inline fun <reified T : Enum<T>> projected(): Array<out T> = enumValues()
        inline fun <reified T> whereValues(): Array<T> where T : Enum<T> = enumValues()
        fun concrete(): Array<E> = enumValues()
        fun nullableArray(): Array<E>? = enumValues()
        fun projectedConcrete(): Array<out E> = enumValues()
        fun contravariantConcrete(): Array<in E> = enumValues()
        fun local(): Array<E> { val result: Array<E> = enumValues(); return result }
        class Adapter<T : Enum<T>>(val values: Array<out T>)
        inline fun <reified T : Enum<T>> adapter(): Adapter<T> = Adapter(enumValues())
        """])
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let calls = try userEnumValuesCalls(ctx)
        #expect(calls.count == 9)
        for (expr, binding) in calls {
            #expect(binding.substitutedTypeArguments.count == 1)
            let element = try #require(binding.substitutedTypeArguments.first)
            let result = try #require(sema.bindings.exprTypes[expr])
            guard case let .classType(array) = sema.types.kind(of: result) else {
                Issue.record("Expected Array<T>")
                continue
            }
            #expect(array.args == [.invariant(element)])
            #expect(array.nullability == .nonNull)
        }
    }

    @Test(arguments: [
        "fun invalid(): Array<String> = enumValues()",
        "fun <T : Enum<T>> invalid(): Array<T> = enumValues()",
        "inline fun <reified T> invalid(): Array<T> = enumValues()",
        "enum class E { A }; fun invalid(): Array<E?> = enumValues()",
        "fun invalid(): Array<*> = enumValues()",
        "fun invalid() = enumValues()",
        "enum class E { A }; fun invalid(): Array<E> = enumValues(1)",
        "enum class E { A }; fun invalid(): Array<E> = enumValues<E, E>()",
    ])
    func rejectsInvalidInferredEnumValues(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-0002"
        })
    }

    @Test
    func explicitEnumValuesTypeArgumentWinsOverExpectedElement() throws {
        let ctx = try semaContext(
            from: """
        enum class E { A }
        enum class F { B }
        fun invalid(): Array<E> = enumValues<F>()
        """,
            expecting: [.error(atLeast: true)],
            includeStdlib: true
        )
        #expect(ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let f = try #require(ctx.symbol("F"))
        let calls = try userEnumValuesCalls(ctx)
        #expect(calls.count == 1)
        let binding = try #require(calls.first?.value)
        let type = try #require(binding.substitutedTypeArguments.first)
        guard case let .classType(element) = sema.types.kind(of: type) else {
            Issue.record("Expected explicit F type")
            return
        }
        #expect(element.classSymbol == f)
    }

    @Test(arguments: ["import kotlin.enumValues", "import kotlin.enumValues as values"])
    func inferredEnumValuesPreservesExplicitImports(importLine: String) throws {
        let name = importLine.contains(" as ") ? "values" : "enumValues"
        let ctx = try makeExpectedEnumValuesContext(sources: ["""
        \(importLine)
        enum class E { A }
        fun enumValues(): String = "USER"
        fun result(): Array<E> = \(name)()
        """])
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let calls = try userEnumValuesCalls(ctx)
        #expect(calls.count == 1)
        #expect(calls.values.allSatisfy { $0.substitutedTypeArguments.count == 1 })
    }

    @Test
    func inferredEnumValuesPreservesUserAndLocalShadowing() throws {
        let ctx = try makeExpectedEnumValuesContext(sources: ["""
        enum class E { A }
        fun enumValues(): Array<E> = arrayOf(E.A)
        fun result(): Array<E> = enumValues()
        fun local(): Array<E> { val enumValues: () -> Array<E> = { arrayOf(E.A) }; return enumValues() }
        """])
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(try userEnumValuesCalls(ctx).isEmpty)
    }

    @Test
    func privateEnumValuesInAnotherFileDoesNotShadowIntrinsic() throws {
        let ctx = try makeExpectedEnumValuesContext(sources: [
            "package example; private fun enumValues(): String = \"USER\"",
            """
            package example
            inline fun <reified T : Enum<T>> values(): Array<T> = enumValues()
            inline fun <reified T : Enum<T>> explicit(): Array<T> = enumValues<T>()
            """,
        ])
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(try userEnumValuesCalls(ctx).count == 2)
    }
}

private func makeExpectedEnumValuesContext(sources: [String]) throws -> CompilationContext {
    return try semaContext(from: sources, includeStdlib: true)
}

private func userEnumValuesCalls(_ ctx: CompilationContext) throws -> [ExprID: CallBinding] {
    let sema = try #require(ctx.sema)
    let ast = try #require(ctx.ast)
    let inputs = Set(ctx.options.inputs)
    return sema.bindings.callBindings.filter { id, _ in
        guard let range = ast.arena.exprRange(id),
              inputs.contains(ctx.sourceManager.path(of: range.start.file))
        else { return false }
        return sema.bindings.stdlibSpecialCallKind(for: id) == .enumValues
    }
}

@Suite
struct FullyQualifiedTypeAliasConstructorTests {
    @Test func resolvesConstructorCallsThroughUnqualifiedJavaLangAliases() throws {
        let facade = """
        package java.lang
        public typealias Object = kotlin.Any
        """
        let consumer = """
        fun makeAny() = Any()
        fun makeObject() = Object()
        """
        try withTemporaryFiles(contents: [facade, consumer]) { inputs in
            let ctx = makeCompilationContext(
                inputs: inputs,
                includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )
            _ = ctx.sourceManager.addFile(
                path: inputs[0],
                contents: Data(facade.utf8),
                origin: .bundledStdlib
            )
            _ = ctx.sourceManager.addFile(path: inputs[1], contents: Data(consumer.utf8))
            try runSema(ctx)
            let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(errors.isEmpty, "\(errors.map { "\($0.code): \($0.message)" })")

            let ast = try #require(ctx.ast)
            let anyCall = try #require(firstExprID(in: ast, path: inputs[1], ctx: ctx) { _, expr in
                guard case let .call(callee, _, _, _) = expr,
                      case let .nameRef(name, _) = ast.arena.expr(callee)
                else {
                    return false
                }
                return ctx.interner.resolve(name) == "Any"
            })
            let objectCall = try #require(firstExprID(in: ast, path: inputs[1], ctx: ctx) { _, expr in
                guard case let .call(callee, _, _, _) = expr,
                      case let .nameRef(name, _) = ast.arena.expr(callee)
                else {
                    return false
                }
                return ctx.interner.resolve(name) == "Object"
            })
            let sema = try #require(ctx.sema)
            let anyBinding = try #require(sema.bindings.callBinding(for: anyCall))
            let objectBinding = try #require(sema.bindings.callBinding(for: objectCall))
            #expect(sema.symbols.symbol(objectBinding.chosenCallee)?.kind == .constructor)
            #expect(objectBinding.chosenCallee == anyBinding.chosenCallee)
            let owner = try #require(sema.symbols.parentSymbol(for: objectBinding.chosenCallee))
            #expect(sema.symbols.symbol(owner)?.fqName.map(ctx.interner.resolve) == ["kotlin", "Any"])
        }
    }

    @Test func resolvesConstructorCallsThroughQualifiedLibraryTypeAliases() throws {
        TestStdlibCache.shared.prepare()
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], allowDefaultStdlibLibrary: true)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
        fun makeFailure() = java.io.IOException("failure")
        """.utf8))
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let call = try #require(memberCallExprIDs(
            named: "IOException", in: ast, path: path, ctx: ctx, interner: ctx.interner
        ).first)
        let sema = try #require(ctx.sema)
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(sema.symbols.symbol(binding.chosenCallee)?.kind == .constructor)
        let owner = try #require(sema.symbols.parentSymbol(for: binding.chosenCallee))
        #expect(sema.symbols.symbol(owner)?.fqName.map(ctx.interner.resolve) == ["kotlinx", "io", "IOException"])
    }

    @Test func resolvesGenericAndAnyConstructorsThroughQualifiedJavaTypeAliases() throws {
        TestStdlibCache.shared.prepare()
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], allowDefaultStdlibLibrary: true)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
        fun main() {
            println(java.util.ArrayList<Int>())
            val value = java.lang.Object()
        }
        """.utf8))
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let arrayListCall = try #require(memberCallExprIDs(
            named: "ArrayList", in: ast, path: path, ctx: ctx, interner: ctx.interner
        ).first)
        let objectCall = try #require(memberCallExprIDs(
            named: "Object", in: ast, path: path, ctx: ctx, interner: ctx.interner
        ).first)
        for (call, expectedOwner) in [
            (arrayListCall, ["kotlin", "collections", "ArrayList"]),
            (objectCall, ["kotlin", "Any"]),
        ] {
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(sema.symbols.symbol(binding.chosenCallee)?.kind == .constructor)
            let owner = try #require(sema.symbols.parentSymbol(for: binding.chosenCallee))
            #expect(sema.symbols.symbol(owner)?.fqName.map(ctx.interner.resolve) == expectedOwner)
        }
    }

    @Test func resolvesJavaUtilDateWithIntEpochLiteral() throws {
        let dateSource = """
        package java.util
        public class Date(
            internal val epochMilliseconds: Long,
        ) {
            public constructor() : this(0L)
            public fun getTime(): Long = epochMilliseconds
        }
        """
        let usageSource = """
        fun main() {
            val date = java.util.Date(0)
            val epoch: Long = date.getTime()
            java.util.Date()
        }
        """
        try withTemporaryFiles(contents: [dateSource, usageSource]) { paths in
            let ctx = makeCompilationContext(
                inputs: paths,
                includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )
            // Keep the bundled Date constructor shape without compiling the full stdlib artifact.
            _ = ctx.sourceManager.addFile(
                path: paths[0], contents: Data(dateSource.utf8), origin: .bundledStdlib
            )
            _ = ctx.sourceManager.addFile(path: paths[1], contents: Data(usageSource.utf8))
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "Expected Date(0) to resolve: \(ctx.diagnostics.diagnostics)")

            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let dateCalls = memberCallExprIDs(
                named: "Date", in: ast, path: paths[1], ctx: ctx, interner: ctx.interner
            )
            let dateCall = try #require(dateCalls.first { call in
                guard case let .memberCall(_, _, _, arguments, _) = ast.arena.expr(call) else { return false }
                return arguments.count == 1
            })
            let defaultCall = try #require(dateCalls.first { call in
                guard case let .memberCall(_, _, _, arguments, _) = ast.arena.expr(call) else { return false }
                return arguments.isEmpty
            })
            guard case let .memberCall(_, _, _, arguments, _) = ast.arena.expr(dateCall) else {
                Issue.record("Expected java.util.Date(0) to be a member-call expression")
                return
            }
            let argument = try #require(arguments.first)
            let binding = try #require(sema.bindings.callBinding(for: dateCall))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let owner = try #require(sema.symbols.parentSymbol(for: binding.chosenCallee))
            let defaultBinding = try #require(sema.bindings.callBinding(for: defaultCall))

            #expect(sema.symbols.symbol(binding.chosenCallee)?.kind == .constructor)
            #expect(sema.symbols.symbol(owner)?.fqName.map(ctx.interner.resolve) == ["java", "util", "Date"])
            #expect(signature.parameterTypes == [sema.types.longType])
            #expect(sema.bindings.exprType(for: argument.expr) == sema.types.longType)
            #expect(sema.symbols.functionSignature(for: defaultBinding.chosenCallee)?.parameterTypes.isEmpty == true)
        }
    }
}
