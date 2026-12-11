@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct CallableReferenceAnyToStringTests {
    @Test func boundAnyToStringReferenceInfersZeroArgumentFunction() throws {
        let ctx = try semaContext(from: """
        annotation class Ann(val value: Int)

        fun main() {
            val a: Any = Ann(1)
            val bound = a::toString
            val unbound: (Any) -> String = Any::toString
        }
        """, includeStdlib: true)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let inputPath = try #require(ctx.options.inputs.first)
        let inputFileID = try #require(ctx.sourceManager.fileID(forPath: inputPath))
        let callableReferences = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard let expr = ast.arena.expr(exprID),
                  case .callableRef = expr,
                  ast.arena.exprRange(exprID)?.start.file == inputFileID
            else { return nil }
            return exprID
        }
        try #require(callableReferences.count == 2)

        let boundReference = callableReferences[0]
        let boundExprType = try #require(sema.bindings.exprType(for: boundReference))
        guard case let .functionType(boundType) = sema.types.kind(of: boundExprType) else {
            Issue.record("Expected a function type for the bound Any::toString reference.")
            return
        }
        #expect(boundType.params.isEmpty)
        #expect(boundType.returnType == sema.types.stringType)
        #expect(!sema.bindings.isUnboundCallableRef(boundReference))
        let expectedTarget = ["kotlin", "Any", "toString"]
        let boundTarget = try #require(sema.bindings.identifierSymbol(for: boundReference))
        #expect(sema.symbols.symbol(boundTarget)?.fqName.map { ctx.interner.resolve($0) } == expectedTarget)

        let unboundReference = callableReferences[1]
        let unboundExprType = try #require(sema.bindings.exprType(for: unboundReference))
        guard case let .functionType(unboundType) = sema.types.kind(of: unboundExprType) else {
            Issue.record("Expected a function type for the unbound Any::toString reference.")
            return
        }
        #expect(unboundType.params == [sema.types.anyType])
        #expect(unboundType.returnType == sema.types.stringType)
        #expect(sema.bindings.isUnboundCallableRef(unboundReference))
        let unboundTarget = try #require(sema.bindings.identifierSymbol(for: unboundReference))
        #expect(sema.symbols.symbol(unboundTarget)?.fqName.map { ctx.interner.resolve($0) } == expectedTarget)
    }
}

@Suite
struct CallableReferenceBuiltinNameCollisionTests {

    private static let decls = """
    package foo

    class Int {
        fun bar(x: Int): Int = x
        fun plus(other: Int): Int = bar(other)
        fun self(): Int = this
    }

    class MyInt {
        fun bar(x: MyInt): MyInt = x
    }

    class String {
        fun self(): String = this
    }

    class Outer {
        class Int {
            fun bar(x: Int): Int = x
        }
    }

    fun takesQualified(x: foo.Int): foo.Int = x
    """

    private func semaErrors(_ source: String) throws -> [Diagnostic] {
        var result: [Diagnostic] = []
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)
            result = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        }
        return result
    }

    @Test
    func qualifiedTypePositionsResolveUserClassifier() throws {
        let errors = try semaErrors(Self.decls + """

        fun main() {
            val a: foo.Int = foo.Int()
            val f: (foo.Int) -> foo.Int = { it }
            val n: Outer.Int = Outer.Int()
            val nf: (foo.Outer.Int) -> foo.Outer.Int = { it }
            val s: String = foo.String()
            val c1 = takesQualified(a).self()
            val c2 = f(a).self()
            val c3 = nf(n).bar(n)
            val c4 = s.self()
        }
        """)
        #expect(errors.isEmpty, "Qualified builtin-colliding type names must resolve to the user classifier: \(errors)")
    }

    @Test
    func qualifiedCallableReferencesResolveUserClassifier() throws {
        let errors = try semaErrors(Self.decls + """

        fun main() {
            val a: foo.Int = foo.Int()
            val b: foo.Int = foo.Int()
            val g: (foo.Int, foo.Int) -> foo.Int = foo.Int::bar
            val p: (foo.Int, foo.Int) -> foo.Int = foo.Int::plus
            val na = Outer.Int()
            val nb = Outer.Int()
            val n: (Outer.Int, Outer.Int) -> Outer.Int = Outer.Int::bar
            val nf: (foo.Outer.Int, foo.Outer.Int) -> foo.Outer.Int = foo.Outer.Int::bar
            val m: (MyInt, MyInt) -> MyInt = MyInt::bar
            val ma = MyInt()
            val mb = MyInt()
            val c1 = g(a, b)
            val c2 = p(a, b)
            val c3 = n(na, nb)
            val c4 = nf(na, nb)
            val c5 = m(ma, mb)
        }
        """)
        #expect(errors.isEmpty, "Qualified callable references to builtin-colliding user classes must resolve: \(errors)")
    }

    @Test
    func unqualifiedCallableReferencesResolveUserClassifier() throws {
        let errors = try semaErrors(Self.decls + """

        fun main() {
            val a: foo.Int = foo.Int()
            val b: foo.Int = foo.Int()
            val g: (Int, Int) -> Int = Int::bar
            val up: (Int, Int) -> Int = Int::plus
            val sr: (String) -> String = String::self
            val s: String = foo.String()
            val c1 = g(a, b)
            val c2 = up(a, b)
            val c3 = sr(s)
        }
        """)
        #expect(errors.isEmpty, "Unqualified callable references to builtin-colliding user classes must resolve: \(errors)")
    }

    @Test
    func kotlinQualifiedAndBarePrimitiveReferencesKeepWorking() throws {
        let errors = try semaErrors("""
        fun main() {
            val qualified: (kotlin.Int, kotlin.Int) -> kotlin.Int = kotlin.Int::plus
            val bare: (Int, Int) -> Int = Int::plus
            val and: (Boolean, Boolean) -> Boolean = Boolean::and
            val k: kotlin.Int = 42
            val c1 = qualified(k, k)
            val c2 = bare(1, 2)
            val c3 = and(true, false)
        }
        """)
        #expect(errors.isEmpty, "kotlin.-qualified and bare primitive callable references must keep working: \(errors)")
    }

    @Test
    func missingMemberOnUserClassifierIsStillRejected() throws {
        let errors = try semaErrors(Self.decls + """

        fun main() {
            val bad: (foo.Int, foo.Int) -> foo.Int = foo.Int::compareTo
        }
        """)
        #expect(
            errors.contains { $0.code == "KSWIFTK-SEMA-0022" },
            "A member that does not exist on the user classifier must still be rejected: \(errors)"
        )
    }
}

@Suite
struct CallableReferenceCompanionFunctionTests {
    @Test
    func objectAndClassNameReferencesBindInheritedSingletonMembers() throws {
        let source = """
        abstract class Base {
            fun foo(): String = "A"
            abstract fun bar(): String
        }
        object Singleton : Base() {
            override fun bar(): String = "C"
        }
        class Some {
            companion object : Base() {
                override fun bar(): String = "B"
            }
        }
        fun probe() {
            val singletonFoo: () -> String = Singleton::foo
            val singletonBar: () -> String = Singleton::bar
            val someFoo: () -> String = Some::foo
            val someBar: () -> String = Some::bar
            val explicitCompanionFoo: () -> String = Some.Companion::foo
            val singletonFooResult: String = (Singleton::foo)()
            val singletonBarResult: String = (Singleton::bar)()
            val someFooResult: String = (Some::foo)()
            val someBarResult: String = (Some::bar)()
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: false)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let references = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard case .callableRef? = ast.arena.expr(exprID) else { return nil }
            return exprID
        }
        try #require(references.count == 9)

        let someReferences = references.filter { reference in
            guard case let .callableRef(receiver?, _, _) = ast.arena.expr(reference),
                  let symbol = sema.bindings.identifierSymbol(for: receiver)
            else {
                return false
            }
            return sema.symbols.symbol(symbol)?.name == ctx.interner.intern("Some")
        }
        try #require(someReferences.count == 4)

        for reference in references {
            let target = try #require(sema.bindings.identifierSymbol(for: reference))
            #expect(sema.symbols.symbol(target)?.kind == .function)
            #expect(!sema.bindings.isUnboundCallableRef(reference))
            guard case let .functionType(function) = sema.types.kind(
                of: try #require(sema.bindings.exprType(for: reference))
            ) else {
                Issue.record("A singleton-bound callable reference should have a function type.")
                continue
            }
            #expect(function.receiver == nil)
            #expect(function.params.isEmpty)
            #expect(function.returnType == sema.types.stringType)
        }
    }
}

@Suite(.serialized)
struct CallableReferenceMemberExtensionFallbackTests {
    private var repository: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    @Test
    func prefersTheMoreSpecificReceiverWithoutStdlib() throws {
        let source = """
        interface Visible
        class Box : Visible { fun render(): String = "member" }
        fun Visible.render(value: Int): String = "broad"
        fun Box.render(value: Int): String = "specific"
        val selected: (Box, Int) -> String = Box::render
        """
        let context = try semaContext(from: source, includeStdlib: false)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let reference = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .callableRef(_, member, _) = expression,
                  context.interner.resolve(member) == "render" else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let target = try #require(sema.bindings.identifierSymbol(for: reference))
        let receiver = try #require(sema.symbols.functionSignature(for: target)?.receiverType)
        guard case let .classType(owner) = sema.types.kind(of: receiver) else {
            Issue.record("Expected a nominal extension receiver")
            return
        }
        let symbol = try #require(sema.symbols.symbol(owner.classSymbol))
        #expect(context.interner.resolve(symbol.name) == "Box")
    }

    @Test
    func selectsExtensionWhenMemberReturnTypeDoesNotMatch() throws {
        let source = """
        class Box { fun render(value: Int): Int = value }
        fun Box.render(value: Int): String = "extension"
        val selected: (Box, Int) -> String = Box::render
        """
        let context = try semaContext(from: source, includeStdlib: false)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let reference = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .callableRef(_, member, _) = expression,
                  context.interner.resolve(member) == "render" else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let target = try #require(sema.bindings.identifierSymbol(for: reference))
        let signature = try #require(sema.symbols.functionSignature(for: target))
        #expect(signature.returnType == sema.types.stringType)
    }

    @Test(arguments: [false, true])
    func selectsApplicableMemberOrExtension(fromSource: Bool) throws {
        let fixture = try String(contentsOf: repository.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/callable_ref_overloaded_member_expected_type.kt"), encoding: .utf8)
        let source = fixture + """

        interface Visible
        class Box : Visible { fun render(): String = "member" }
        fun Box.render(): String = "shadowed"
        fun Visible.render(radix: Int): String = "less specific"
        fun Box.render(radix: Int): String = "extension"
        fun select(box: Box) {
            val unboundMember: (Box) -> String = Box::render
            val unboundExtension: (Box, Int) -> String = Box::render
            val boundMember: () -> String = box::render
            val boundExtension: (Int) -> String = box::render
        }
        """
        let context = try frontend(source, fromSource: fromSource)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let references = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(id, in: context),
                  case let .callableRef(_, member, _) = expression,
                  context.interner.resolve(member) == "render" else { return nil }
            return id
        }
        let signatures = references.compactMap { id in
            sema.bindings.identifierSymbol(for: id).flatMap { sema.symbols.functionSignature(for: $0) }
        }
        #expect(references.count == 4)
        #expect(signatures.filter { $0.parameterTypes.isEmpty }.count == 2)
        #expect(signatures.filter { $0.parameterTypes.count == 1 }.count == 2)
        #expect(signatures.filter { $0.parameterTypes.count == 1 }.allSatisfy {
            guard let receiver = $0.receiverType,
                  case let .classType(owner) = sema.types.kind(of: receiver),
                  let symbol = sema.symbols.symbol(owner.classSymbol) else { return false }
            return context.interner.resolve(symbol.name) == "Box"
        })
    }

    @Test(arguments: [false, true])
    func rejectsIncompatibleAndAmbiguousExtensions(fromSource: Bool) throws {
        let source = """
        interface A
        interface B
        class Box : A, B { fun render(): String = "member" }
        fun A.render(radix: Int): String = "a"
        fun B.render(radix: Int): String = "b"
        val incompatible: (Box, Boolean) -> String = Box::render
        val ambiguous: (Box, Int) -> String = Box::render
        """
        let context = try frontend(source, fromSource: fromSource)
        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 2, "\(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-TYPE-0001" }, "\(errors)")
    }

    private func frontend(_ source: String, fromSource: Bool) throws -> CompilationContext {
        let path = "/tmp/callable-reference-member-extension-fallback.kt"
        let stdlib: String?
        if fromSource {
            stdlib = nil
        } else {
            TestStdlibCache.shared.prepare()
            stdlib = try #require(CompilerOptions.defaultStdlibLibraryPath)
        }
        return CompilerDriver().runFrontend(options: CompilerOptions(
            moduleName: "CallableReferenceMemberExtensionFallback", inputs: [path],
            outputPath: "/tmp/callable-reference-member-extension-fallback", emit: .kirDump,
            target: defaultTargetTriple(), stdlibLibraryPath: stdlib, allowDefaultStdlibLibrary: !fromSource
        ), inMemorySources: [path: Data(source.utf8)]).context
    }
}

@Suite
struct CallableReferenceSamConversionTests {

    @Test func testCallableRefPassedToFunInterfaceParameter() throws {
        let source = try diffCaseSource("callable_ref_sam_as_argument.kt", file: #filePath)

        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(
            errors.isEmpty,
            "Callable reference passed to a fun-interface parameter should type-check, got: \(errors)"
        )
    }

    @Test func testCallableRefSamConversionRejectsIncompatibleReference() throws {
        let source = """
        fun interface IntOp { fun apply(a: Int, b: Int): Int }

        fun useOp(o: IntOp): Int = o.apply(10, 4)

        fun unrelated(s: String): Int = s.length

        fun main() {
            println(useOp(::unrelated))
        }
        """

        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(
            ctx.diagnostics.hasError,
            "A callable reference whose signature does not match the SAM method should be rejected"
        )
    }
}

@Suite
struct CallableReferenceUnitCoercionTests {
    @Test
    func boundBooleanReferenceCoercesInsideGenericReceiverLambda() throws {
        let source = """
        class StringSink {
            fun add(value: String): Boolean = true
        }

        fun <T> T.apply2(block: T.() -> Unit): T {
            block()
            return this
        }

        fun use(sink: StringSink): String = "oak".apply2(sink::add)
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "A bound Boolean reference should adapt to a Unit block: \(errors)")
    }

    @Test
    func boundBooleanReferenceCoercesToConcreteUnitFunctionType() throws {
        let source = """
        class StringSink {
            fun add(value: String): Boolean = true
        }

        fun consume(block: String.() -> Unit) {}
        fun use(sink: StringSink) { consume(sink::add) }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
    }

    @Test
    func storedBooleanFunctionValueDoesNotCoerceToUnit() throws {
        let source = """
        fun consume(block: (String) -> Unit) {}
        fun returnsBoolean(value: String): Boolean = true

        fun use() {
            val callback: (String) -> Boolean = ::returnsBoolean
            consume(callback)
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }

    @Test
    func storedCallableReferenceValueDoesNotCoerceToUnit() throws {
        let source = """
        fun consume(block: String.() -> Unit) {}
        fun returnsBoolean(value: String): Boolean = true

        fun use() {
            val callback = ::returnsBoolean
            consume(callback)
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }
}
