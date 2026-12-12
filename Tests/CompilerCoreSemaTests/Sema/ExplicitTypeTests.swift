@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct ExplicitContextArgumentTests {
    @Test
    func namedContextArgumentMapsAndLowersToContextSlot() throws {
        let source = """
        context(c: Int)
        fun render(v: String): String = "$c$v"
        fun caller(): String = render(c = 1, v = "OK")
        """
        let ctx = try kirContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let call = try call(named: "render", path: ctx.inputPath(), in: ctx)
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(binding.contextParameterArgumentMapping == [0: 0])
        #expect(binding.parameterMapping == [1: 0])

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "caller", in: module, interner: ctx.interner)
        let callInstruction = try #require(body.first { instruction in
            guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
            return symbol == binding.chosenCallee
        })
        guard case let .call(_, _, arguments, _, _, _, _, _) = callInstruction else {
            Issue.record("Expected the render call in caller's KIR body.")
            return
        }
        #expect(arguments.compactMap(module.arena.exprType) == [sema.types.intType, sema.types.stringType])
    }

    @Test
    func incompatibleExplicitContextArgumentDoesNotReportMissingContext() throws {
        let source = """
        context(c: Int)
        fun render(v: String) {}
        fun caller() { render(c = "wrong", v = "OK") }
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-CTX-002" })
    }

    @Test
    func explicitContextArgumentDisambiguatesAgainstValueParameterOverload() throws {
        let source = """
        open class Parent
        class Child : Parent()
        fun choose(x: Parent): String = "value"
        context(x: Child) fun choose(): String = "context"
        fun caller(): String = choose(x = Child())
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let call = try call(named: "choose", path: ctx.inputPath(), in: ctx)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        let child = try #require(ctx.symbol("Child"))
        #expect(signature.contextParameterTypes == [sema.types.make(.classType(ClassType(
            classSymbol: child, args: [], nullability: .nonNull
        )))])
        #expect(binding.contextParameterArgumentMapping == [0: 0])
        #expect(binding.parameterMapping.isEmpty)
    }

    @Test
    func explicitContextArgumentKeepsSourceEvaluationOrder() throws {
        let source = """
        context(c: Int)
        fun render(v: String): String = "$c$v"
        fun contextValue(): Int = 1
        fun value(): String = "OK"
        fun caller(): String = render(v = value(), c = contextValue())
        """
        let ctx = try kirContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "caller", in: module, interner: ctx.interner)
        let calledSymbols = body.compactMap { instruction -> SymbolID? in
            guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return nil }
            return symbol
        }
        let valueSymbol = try #require(ctx.symbol("value"))
        let contextValueSymbol = try #require(ctx.symbol("contextValue"))
        let call = try call(named: "render", path: ctx.inputPath(), in: ctx)
        let renderSymbol = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        guard let valueIndex = calledSymbols.firstIndex(of: valueSymbol),
              let contextIndex = calledSymbols.firstIndex(of: contextValueSymbol),
              let renderIndex = calledSymbols.firstIndex(of: renderSymbol)
        else {
            Issue.record("Expected both argument producers and render in caller's KIR body.")
            return
        }
        #expect(valueIndex < contextIndex && contextIndex < renderIndex)
    }

    private func call(named name: String, path: String, in ctx: CompilationContext) throws -> ExprID {
        let ast = try #require(ctx.ast)
        let calls = allExprIDs(in: ast, path: path, ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(calleeName, _) = ast.arena.expr(callee)
            else { return false }
            return ctx.interner.resolve(calleeName) == name
        }
        #expect(calls.count == 1)
        return try #require(calls.first)
    }
}

@Suite
struct ExplicitAnnotationUseSiteTargetTests {
    private static let declarations = """
    @Target(AnnotationTarget.PROPERTY) annotation class PropertyMark
    @Target(AnnotationTarget.FIELD) annotation class FieldMark
    @Target(AnnotationTarget.PROPERTY_GETTER) annotation class GetterMark
    @Target(AnnotationTarget.PROPERTY_SETTER) annotation class SetterMark
    @Target(AnnotationTarget.VALUE_PARAMETER) annotation class ReceiverMark
    class Delegate {
        operator fun getValue(thisRef: Any?, property: Any?): Int = 42
    }
    """

    @Test
    func preservesSymbolsTypesAndAnnotationMetadata() throws {
        let ctx = try semaContext(from: Self.declarations + "\n" + """
        @property:PropertyMark @field:FieldMark @get:GetterMark @set:SetterMark var stored: Int = 0
        @delegate:FieldMark val delegated: Int by Delegate()
        fun @receiver:ReceiverMark String.measured(): Int = 1
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let stored = try #require(ctx.symbol("stored"))
        let delegated = try #require(ctx.symbol("delegated"))
        let measured = try #require(ctx.symbol("measured"))

        #expect(sema.symbols.symbol(stored)?.kind == .property)
        #expect(sema.symbols.propertyType(for: stored) == sema.types.intType)
        #expect(sema.symbols.annotations(for: stored).compactMap(\.useSiteTarget) == ["property", "field", "get", "set"])
        #expect(sema.symbols.symbol(delegated)?.kind == .property)
        #expect(sema.symbols.propertyType(for: delegated) == sema.types.intType)
        #expect(sema.symbols.annotations(for: delegated).compactMap(\.useSiteTarget) == ["delegate"])
        #expect(sema.symbols.symbol(measured)?.kind == .function)
        let signature = try #require(sema.symbols.functionSignature(for: measured))
        #expect(signature.receiverType == sema.types.stringType)
        #expect(signature.returnType == sema.types.intType)
        #expect(sema.symbols.annotations(for: measured).compactMap(\.useSiteTarget) == ["receiver"])
    }

    @Test
    func preservesTargetAndStorageDiagnostics() throws {
        let code = "KSWIFTK-SEMA-ANNOTATION-TARGET"
        _ = try semaContext(from: Self.declarations + "\n" + """
        @property:FieldMark val property: Int = 1
        @field:FieldMark val backingField: Int by Delegate()
        @delegate:FieldMark val delegateField: Int = 2
        @get:SetterMark @set:GetterMark var accessors: Int = 3
        fun @receiver:PropertyMark String.badReceiver(): Int = 4
        """, expecting: [
            .error(code, containing: "Annotation 'FieldMark' is not applicable to a property."),
            .error(code, containing: "Annotation 'FieldMark' is not applicable to a backing field."),
            .error(code, containing: "Annotation 'FieldMark' is not applicable to a delegate storage field."),
            .error(code, containing: "Annotation 'SetterMark' is not applicable to a property getter."),
            .error(code, containing: "Annotation 'GetterMark' is not applicable to a property setter."),
            .error(code, containing: "Annotation 'PropertyMark' is not applicable to an extension receiver."),
        ], includeStdlib: false)
    }
}

@Suite
struct ExplicitGenericIntegerLiteralTests {
    @Test(arguments: [false, true])
    func arrayOfLiteralsUseExplicitElementType(useCache: Bool) throws {
        let source = """
        fun main() {
            val bytes = arrayOf<Byte>(1, 2, -128, +127)
            val shorts = arrayOf<Short>(3, 4, -32768, +32767)
            val nullableBytes = arrayOf<Byte?>(5, null)
            val ints = arrayOf(6, 7)
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path], frontendFlags: useCache ? ["sema-cache"] : [],
                                includeStdlib: true
            )
            try runSema(ctx)
            let hasError = ctx.diagnostics.hasError
            #expect(!hasError, "\(ctx.diagnostics.diagnostics.map { $0.message })")
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            for (value, expected) in [(1, sema.types.byteType), (2, sema.types.byteType),
                                      (3, sema.types.shortType), (4, sema.types.shortType),
                                      (5, sema.types.byteType), (6, sema.types.intType),
                                      (7, sema.types.intType)] {
                let literal = try #require(firstExprID(in: ast, path: path, ctx: ctx) { _, expr in
                    if case let .intLiteral(actual, _) = expr { return actual == Int64(value) }
                    return false
                })
                let actual = sema.bindings.exprType(for: literal)
                #expect(actual == expected)
            }
            for (index, expr) in ast.arena.exprs.enumerated() {
                let exprID = ExprID(rawValue: Int32(index))
                guard let range = ast.arena.exprRange(exprID),
                      ctx.sourceManager.path(of: range.start.file) == path,
                      case let .unaryExpr(op, operand, _) = expr,
                      case let .intLiteral(value, _) = ast.arena.expr(operand),
                      [128, 127, 32768, 32767].contains(value)
                else { continue }
                let expected = value < 200 ? sema.types.byteType : sema.types.shortType
                let actual = sema.bindings.exprType(for: exprID)
                #expect(actual == expected)
                if op == .unaryPlus {
                    let operandType = sema.bindings.exprType(for: operand)
                    #expect(operandType == expected)
                }
            }
        }
    }

    @Test(arguments: [false, true])
    func incompatibleArgumentsRemainRejected(useCache: Bool) throws {
        let source = """
        fun main() {
            arrayOf<Byte>(1)
            arrayOf<Short>(1)
            val value: Int = 1
            arrayOf<Byte>(128)
            arrayOf<Byte>(-129)
            arrayOf<Short>(32768)
            arrayOf<Short>(-32769)
            arrayOf<Byte>(value)
            arrayOf<Short>(value)
            arrayOf<Byte>(1L)
            arrayOf<Short>(1L)
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error(count: 8)], frontendFlags: useCache ? ["sema-cache"] : [], includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 8, "\(errors.map { $0.message })")
    }

    @Test func explicitGenericVarargUsesMappedTypeParameter() throws {
        let source = """
        fun <A, B> choose(first: A, vararg values: B): B = values[0]
        fun main() {
            val value: Byte = choose<String, Byte>("tag", 8, 9)
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)
            let hasError = ctx.diagnostics.hasError
            #expect(!hasError, "\(ctx.diagnostics.diagnostics.map { $0.message })")
        }
    }
}

@Suite
struct ExplicitGenericSubtypeArgumentTests {
    @Test(arguments: [false, true])
    func subclassAndObjectArgumentsPreserveGenericWrapper(useCache: Bool) throws {
        let source = """
        abstract class ArgType<T : Any>(val hasParameter: kotlin.Boolean)
        open class Impl : ArgType<kotlin.Boolean>(false)
        object Bool2 : ArgType<Boolean>(false)
        object QualifiedBool : ArgType<kotlin.Boolean>(false)
        open class Forward<T : Any> : ArgType<T>(false)
        class Indirect : Forward<kotlin.Boolean>()
        class Opt1<T : Any>(val type: ArgType<T>)
        fun <T : Any> take(t: ArgType<T>) {}

        val inferred = Opt1(Impl())
        val explicit = Opt1<Boolean>(Impl())
        val singleton = Opt1<Boolean>(Bool2)
        val cast = Opt1<Boolean>(Bool2 as ArgType<Boolean>)
        val function = take<Boolean>(Impl())
        val objectFunction = take<Boolean>(Bool2)
        val qualifiedObject = Opt1<Boolean>(QualifiedBool)
        val indirect = Opt1<Boolean>(Indirect())
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path], frontendFlags: useCache ? ["sema-cache"] : [], includeStdlib: false
            )
            try runSema(ctx)
            let hasError = ctx.diagnostics.hasError
            #expect(!hasError, "\(ctx.diagnostics.diagnostics.map { $0.message })")
            let sema = try #require(ctx.sema)
            let argType = try #require(ctx.symbol("ArgType"))
            for name in ["Impl", "Bool2", "QualifiedBool", "Indirect"] {
                let symbol = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(name)]))
                let arguments = sema.types.liftedNominalSupertypeArgs(from: symbol, childArgs: [], to: argType)
                #expect(arguments == [.invariant(sema.types.booleanType)])
            }
        }
    }

    @Test(arguments: ["Opt1<Boolean>(Impl())", "take<Boolean>(Impl())",
                      "Opt1<Boolean>(Bool2)", "take<Boolean>(Bool2)"])
    func incompatibleInheritedTypeArgumentRemainsRejected(call: String) throws {
        let source = """
        abstract class ArgType<T : Any>(val hasParameter: kotlin.Boolean)
        class Impl : ArgType<String>(false)
        object Bool2 : ArgType<String>(false)
        class Opt1<T : Any>(val type: ArgType<T>)
        fun <T : Any> take(t: ArgType<T>) {}
        val result = \(call)
        """
        let ctx = try semaContext(from: source, expecting: [.error(count: 1)], includeStdlib: false)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 1, "\(errors.map { $0.message })")
    }
}

@Suite
struct ExplicitTypeArgumentInferencePlaceholderTests {
    private func makeTestContext(_ source: String) throws -> CompilationContext {
        TestStdlibCache.shared.prepare()
        let library = try #require(CompilerOptions.defaultStdlibLibraryPath, "Shared stdlib artifact must be available")
        let manifest = URL(fileURLWithPath: library).appendingPathComponent("manifest.json")
        try #require(FileManager.default.fileExists(atPath: manifest.path), "Shared stdlib artifact must have a manifest")
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, stdlibLibraryPath: library)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(ctx)
        return ctx
    }

    @Test
    func infersHolesFromArgumentsAndExpectedTypes() throws {
        let ctx = try makeTestContext("""
        class Box<T, U>(val value: U)
        class PairBox<A, B>(val first: A, val second: B)
        interface Marker
        class Marked : Marker
        class Bounded<T : Marker, U>(val value: T, val label: U)

        fun <A, B> pair(first: A, second: B): PairBox<A, B> = PairBox(first, second)
        fun fromArgument(): String = Box<Int, _>("OK").value
        fun fromExpectedType(): Box<Int, String> = Box<Int, _>("OK")
        fun multipleHoles(): PairBox<String, Long> = PairBox<_, _>("OK", 1L)
        fun genericFunctionHole(): PairBox<Int, String> = pair<Int, _>(1, "OK")
        fun collectionFactoryHoles() = listOf<_>("OK")
        fun mapFactoryHoles() = mapOf<_, _>("answer" to 42)
        fun boundedHole(): Bounded<Marked, String> = Bounded<_, String>(Marked(), "OK")
        """)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let pairCall = try #require(nameRefCallExprID(named: "pair", in: ast, interner: ctx.interner))
        let pairType = try #require(sema.bindings.exprType(for: pairCall))
        guard case let .classType(pairBox) = sema.types.kind(of: pairType) else {
            Issue.record("Expected pair() to return PairBox")
            return
        }
        #expect(pairBox.args == [.invariant(sema.types.intType), .invariant(sema.types.stringType)])

        let listCall = try #require(nameRefCallExprID(named: "listOf", in: ast, interner: ctx.interner))
        guard let listType = sema.bindings.exprType(for: listCall),
              case let .classType(list) = sema.types.kind(of: listType)
        else {
            Issue.record("Expected listOf<_> to return a generic List")
            return
        }
        #expect(list.args == [.invariant(sema.types.stringType)])

        let mapCall = try #require(nameRefCallExprID(named: "mapOf", in: ast, interner: ctx.interner))
        guard let mapType = sema.bindings.exprType(for: mapCall),
              case let .classType(map) = sema.types.kind(of: mapType)
        else {
            Issue.record("Expected mapOf<_, _> to return a generic Map")
            return
        }
        #expect(map.args == [.invariant(sema.types.stringType), .invariant(sema.types.intType)])
    }

    @Test
    func inferredHoleStillHasToSatisfyItsUpperBound() throws {
        let ctx = try makeTestContext("""
        interface Marker
        class Bounded<T : Marker, U>(val value: T, val label: U)
        fun invalid() = Bounded<_, String>("not marked", "label")
        """)

        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-BOUND"
        }, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func unresolvedNamedTypeArgumentStillReportsItsName() throws {
        let ctx = try makeTestContext("""
        class Box<T, U>(val value: U)
        fun invalid() = Box<Missing, _>("value")
        """)

        let unresolvedTypes = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0025" }
        #expect(unresolvedTypes.count == 1, "\(ctx.diagnostics.diagnostics)")
        #expect(unresolvedTypes.first?.message.contains("Missing") == true)
        #expect(unresolvedTypes.allSatisfy { !$0.message.contains("'_'" ) })
    }
}
