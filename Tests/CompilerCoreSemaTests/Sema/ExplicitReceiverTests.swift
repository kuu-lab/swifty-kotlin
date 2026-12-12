@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

/// KUU-1453: an explicit `recv.name` without parentheses is property-access
/// syntax. Kotlin/JVM rejects it for functions with
/// "function invocation 'name()' expected" — only real properties, property
/// accessors, and the bundled property-facade decls may bind that way.
@Suite
struct ExplicitReceiverFunctionInvocationSyntaxTests {

    private func compileAndCollectDiagnostics(_ source: String) throws -> DiagnosticEngine {
        var result: DiagnosticEngine?
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)
            result = ctx.diagnostics
        }
        return try requireTestValue(result, "Expected diagnostics after Sema")
    }

    @Test
    func memberFunctionPropertySyntaxIsRejected() throws {
        let diagnostics = try compileAndCollectDiagnostics("""
        class C { fun m(): Int = 7 }

        fun main() {
            val c = C()
            println(c.m)
        }
        """)

        let found = diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0309" }
        #expect(found, "Expected SEMA-0309 for member function property syntax, got: \(diagnostics.diagnostics.map(\.code))")
    }

    @Test
    func toStringFunctionPropertySyntaxIsRejected() throws {
        let diagnostics = try compileAndCollectDiagnostics("""
        class C { override fun toString(): String = "C" }
        class PropertyHolder { val toString: String = "property" }

        fun main() {
            val number = 1.toString
            val c = C()
            val member = c.toString
            val any: Any = c
            val anyToString = any.toString
            val nullable: Any? = c
            val safeToString = nullable?.toString
            val propertyToString = PropertyHolder().toString
            println(1.toString())
            println(c.toString())
        }
        """)

        let invocationErrors = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0309" }
        #expect(
            invocationErrors.count == 4,
            "Expected SEMA-0309 for each bare toString member access, got: \(diagnostics.diagnostics.map(\.code))"
        )
        #expect(
            diagnostics.diagnostics.filter { $0.severity == .error }.count == 4,
            "Explicit toString() calls should remain valid, got: \(diagnostics.diagnostics)"
        )
    }

    @Test
    func userExtensionFunctionPropertySyntaxIsRejected() throws {
        let diagnostics = try compileAndCollectDiagnostics("""
        fun <T> List<T>.myProp(): Int = 99

        fun main() {
            val l = listOf(1, 2, 3)
            println(l.myProp)
        }
        """)

        let found = diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0309" }
        #expect(found, "Expected SEMA-0309 for extension function property syntax, got: \(diagnostics.diagnostics.map(\.code))")
    }

    @Test
    func bundledExtensionFunctionPropertySyntaxIsRejected() throws {
        let diagnostics = try compileAndCollectDiagnostics("""
        fun main() {
            val l = listOf(1, 2, 3)
            println(l.first)
        }
        """)

        let found = diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0309" }
        #expect(found, "Expected SEMA-0309 for bundled extension function property syntax, got: \(diagnostics.diagnostics.map(\.code))")
    }

    @Test
    func safeCallFunctionPropertySyntaxIsRejected() throws {
        let diagnostics = try compileAndCollectDiagnostics("""
        class C { fun m(): Int = 7 }

        fun main() {
            val c: C? = C()
            println(c?.m)
        }
        """)

        let found = diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0309" }
        #expect(found, "Expected SEMA-0309 for safe-call function property syntax, got: \(diagnostics.diagnostics.map(\.code))")
    }

    @Test
    func explicitFunctionInvocationsAreAccepted() throws {
        let diagnostics = try compileAndCollectDiagnostics("""
        class C { fun m(): Int = 7 }
        fun <T> List<T>.myProp(): Int = 99

        fun main() {
            val c = C()
            println(c.m())
            val l = listOf(1, 2, 3)
            println(l.myProp())
            println(l.first())
        }
        """)

        let errors = diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected errors for explicit invocations: \(errors)")
    }

    @Test
    func functionValueInvokePropertySyntaxIsRejected() throws {
        let diagnostics = try compileAndCollectDiagnostics("""
        fun main() {
            val f: Function0<Int> = { 7 }
            println(f.invoke)
        }
        """)

        let found = diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0309" }
        #expect(found, "Expected SEMA-0309 for function-value invoke property syntax, got: \(diagnostics.diagnostics.map(\.code))")
    }

    @Test
    func bundledPropertyFacadesAreAccepted() throws {
        let diagnostics = try compileAndCollectDiagnostics("""
        fun main() {
            val l = listOf(1, 2, 3)
            println(l.lastIndex)
            println(l.indices)
            val s = "abc"
            println(s.lastIndex)
            println(s.indices)
        }
        """)

        let errors = diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected errors for bundled property facades: \(errors)")
    }

    @Test
    func syntheticCharPropertyFacadesAreAccepted() throws {
        let diagnostics = try compileAndCollectDiagnostics("""
        fun main() {
            val ch = 'a'
            println(ch.code)
            println(ch.category)
            println(ch.directionality)
        }
        """)

        let errors = diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected errors for Char property facades: \(errors)")
    }

    @Test(arguments: ["code", "category", "directionality"])
    func syntheticCharPropertyInvocationsAreRejected(name: String) throws {
        for access in ["'a'.\(name)()", "value?.\(name)()"] {
            let diagnostics = try compileAndCollectDiagnostics("""
            fun main() {
                val value: Char? = 'a'
                println(\(access))
            }
            """)
            #expect(diagnostics.hasError, "\(access) must not invoke a synthetic property facade")
        }
    }

    @Test
    func sameNamedCharExtensionFunctionsRemainCallable() throws {
        let diagnostics = try compileAndCollectDiagnostics("""
        fun Char.code(): Int = this.code + 10
        fun Char.category(): Int = 20
        fun Char.directionality(): Int = 30
        fun main() {
            val value: Char? = 'a'
            println('a'.code()); println(value?.code())
            println('a'.category()); println('a'.directionality())
            println('a'.code); println('a'.category); println('a'.directionality)
        }
        """)
        #expect(!diagnostics.hasError, "Unexpected errors: \(diagnostics.diagnostics)")
    }

    @Test
    func charCodeValuesUseThePropertyInvokeBridge() throws {
        let ctx = try kirContext(from: """
        operator fun Int.invoke(delta: Int): Int = this + delta
        fun read(): Int = 'a'.code(20)
        """, emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "read", in: module, interner: ctx.interner)
        let calls = body.compactMap { instruction -> String? in
            if case let .call(_, callee, _, _, _, _, _, _) = instruction { return ctx.interner.resolve(callee) }
            return nil
        }
        #expect(calls.filter { $0 == "kk_char_code" }.count == 1)
        #expect(calls.filter { $0 == "invoke" }.count == 1)
    }

    @Test
    func sameNamedCharExtensionCallBypassesCharCodeBridge() throws {
        let ctx = try kirContext(from: """
        fun Char.code(): Int = this.code + 10
        fun main() {
            println('a'.code())
        }
        """, emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let calls = body.compactMap { instruction -> String? in
            if case let .call(_, callee, _, _, _, _, _, _) = instruction { return ctx.interner.resolve(callee) }
            return nil
        }
        #expect(calls.filter { $0 == "kk_char_code" }.isEmpty)
    }

    @Test
    func localExtensionFunctionOnInterfaceReceiverIsInvocable() throws {
        // KUU-3023: a local extension declared inside a body resolves through
        // the lexical function-value path when invoked on an interface-typed
        // variable. The synthesized callee reference must not be mistaken for
        // a bare function name (KUU-3007).
        let diagnostics = try compileAndCollectDiagnostics("""
        interface Src {
            val size: Long
        }
        class Data(override val size: Long) : Src
        fun topLevel(s: Src) {
            fun Src.helper2(): Long = size
            println(s.helper2())
        }
        fun main() {
            topLevel(Data(7))
        }
        """)

        let errors = diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected errors for local extension call on interface receiver: \(errors)")
    }

    @Test
    func localExtensionFunctionPropertySyntaxIsRejected() throws {
        // KUU-3023: dropping the call parentheses on the same local extension
        // must still require invocation syntax.
        let diagnostics = try compileAndCollectDiagnostics("""
        interface Src {
            val size: Long
        }
        fun topLevel(s: Src) {
            fun Src.helper2(): Long = size
            println(s.helper2)
        }
        """)

        let found = diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0309" }
        #expect(found, "Expected SEMA-0309 for local extension property syntax, got: \(diagnostics.diagnostics.map(\.code))")
    }

    @Test
    func bundledJavaIsGetterFunctionsAreAccepted() throws {
        // KUU-4047: bundled `java.*` shims declare Java `is`-getters as
        // ordinary Kotlin member functions. On the JVM those methods are
        // reachable as both `o.isPresent()` and the synthetic property
        // `o.isPresent`, so property-syntax reads keep binding the `isX()`
        // call on bundled `java.*` receivers.
        let diagnostics = try compileAndCollectDiagnostics("""
        import java.util.Optional
        import java.util.OptionalInt
        import java.util.BitSet
        import java.util.concurrent.LinkedBlockingQueue

        fun main() {
            val o = Optional.of(5)
            println(o.isPresent)
            println(o.isEmpty)
            println(o.isPresent())
            println(o.isEmpty())
            val oi = OptionalInt.of(3)
            println(oi.isPresent)
            println(oi.isEmpty)
            println(BitSet().isEmpty)
            println(LinkedBlockingQueue<Int>().isEmpty)
            val nullable: Optional<Int>? = Optional.of(1)
            println(nullable?.isPresent)
            Optional.of(1).run { println(isPresent) }
        }
        """)

        let errors = diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected errors for bundled java is-getters: \(errors)")
    }

    @Test
    func kotlinReceiverIsNamedFunctionsStillRequireInvocation() throws {
        // The `is`-getter convention is JVM interop only: Kotlin receivers —
        // including `java.util` typealiases that resolve to `kotlin.*`
        // classes — keep the invocation-syntax requirement.
        let diagnostics = try compileAndCollectDiagnostics("""
        class C { fun isReady(): Boolean = true }

        fun main() {
            val l = listOf(1, 2)
            println(l.isEmpty)
            println("x".isEmpty)
            println(C().isReady)
            val al = java.util.ArrayList<Int>()
            println(al.isEmpty)
        }
        """)

        let invocationErrors = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0309" }
        #expect(
            invocationErrors.count == 4,
            "Expected SEMA-0309 for each non-java-nominal receiver, got: \(diagnostics.diagnostics.map(\.code))"
        )
    }

    @Test
    func userJavaPackageClassIsGetterIsRejected() throws {
        // A user class declared in a `java.*` package is still a Kotlin
        // class — only bundled `java.*` shims get the convention.
        let diagnostics = try compileAndCollectDiagnostics("""
        package java.util
        class Foo { fun isFake(): Boolean = true }
        fun main() { println(Foo().isFake) }
        """)

        let found = diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0309" }
        #expect(found, "Expected SEMA-0309 for user java.* class, got: \(diagnostics.diagnostics.map(\.code))")
    }

    @Test
    func extensionPropertyNamedLikeCollectionFunctionIsAccepted() throws {
        // KUU-4387: `var MutableList<Int>.last` shares its name with the
        // bundled `last()` collection function. Property-access syntax must
        // bind the property — the collection member-call fast path only
        // models invocations and must not claim `recv.name` first.
        let diagnostics = try compileAndCollectDiagnostics("""
        var MutableList<Int>.last: Int
            get() = this[size - 1]
            set(v) { this[size - 1] = v }

        val List<Int>.first: Int
            get() = this[0]

        fun main() {
            val l = mutableListOf(1, 2, 3)
            println(l.last)
            l.last = 9
            println(l)
            println(l.first)
            println(l.last())
        }
        """)

        let errors = diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected errors for colliding extension property: \(errors)")
    }

    @Test
    func declaredPropertiesAreAccepted() throws {
        let diagnostics = try compileAndCollectDiagnostics("""
        class C { val p: Int = 3 }
        val List<Int>.elems: Int get() = 5

        fun main() {
            val c = C()
            println(c.p)
            val l = listOf(1, 2, 3)
            println(l.elems)
        }
        """)

        let errors = diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected errors for declared properties: \(errors)")
    }
}

@Suite
struct ExplicitBackingFieldTypeRefinementTests {
    @Test
    func refinesPropertyReadsFromAnInferredValBackingFieldType() throws {
        let ctx = makeContext("""
        val items: List<String>
            field = mutableListOf()

        fun append(): String {
            items.add("OK")
            return items.last()
        }
        """)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let property = try #require(ctx.symbol("items"))
        let declaredType = try #require(sema.symbols.propertyType(for: property))
        let backingField = try #require(sema.symbols.backingFieldSymbol(for: property))
        let backingFieldType = try #require(sema.symbols.propertyType(for: backingField))
        let ast = try #require(ctx.ast)
        let backingInitializerType = ast.files
            .flatMap(\.topLevelDecls)
            .compactMap { declID -> TypeID? in
                guard case let .propertyDecl(property)? = ast.arena.decl(declID),
                      let explicitField = property.explicitBackingField,
                      let initializer = explicitField.initializer
                else {
                    return nil
                }
                return sema.bindings.exprType(for: initializer)
            }
        let itemReadTypes = ast.arena.exprs.indices.compactMap { rawID -> TypeID? in
            let id = ExprID(rawValue: Int32(rawID))
            guard case let .nameRef(name, _)? = ast.arena.expr(id),
                  name == ctx.interner.intern("items")
            else {
                return nil
            }
            return sema.bindings.exprType(for: id)
        }

        #expect(
            !ctx.diagnostics.hasError,
            "errors=\(ctx.diagnostics.diagnostics.filter { $0.severity == .error }.map(\.message)); declared=\(sema.types.renderType(declaredType)); storage=\(sema.types.renderType(backingFieldType)); initializer=\(backingInitializerType.map(sema.types.renderType)); reads=\(itemReadTypes.map(sema.types.renderType))"
        )

        #expect(className(of: declaredType, sema: sema, interner: ctx.interner) == ["kotlin", "collections", "List"])
        #expect(className(of: backingFieldType, sema: sema, interner: ctx.interner) == ["kotlin", "collections", "MutableList"])
        #expect(sema.types.renderType(backingFieldType).contains("String"))

        #expect(itemReadTypes.count == 2)
        #expect(itemReadTypes.allSatisfy { $0 == backingFieldType })
    }

    @Test
    func doesNotRefineMutablePropertiesOrReadOnlyListValues() throws {
        let ctx = makeContext("""
        var mutableItems: List<String>
            field = mutableListOf()

        val readOnlyItems: List<String>
            field = listOf()

        fun rejectMutablePropertyWrite() { mutableItems.add("NO") }
        fun rejectReadOnlyInitializerWrite() { readOnlyItems.add("NO") }
        fun rejectListParameterWrite(items: List<String>) { items.add("NO") }
        """)
        try runSema(ctx)
        let unresolvedAddDiagnostics = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0024"
        }
        #expect(unresolvedAddDiagnostics.count == 3, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func keepsTheBackingInitializerGenericTypeNarrowerThanThePublicPropertyType() throws {
        let ctx = makeContext("""
        val items: List<Any>
            field = mutableListOf("OK")

        fun rejectWidenedElement() { items.add(Any()) }
        """)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let property = try #require(ctx.symbol("items"))
        let declaredType = try #require(sema.symbols.propertyType(for: property))
        let backingField = try #require(sema.symbols.backingFieldSymbol(for: property))
        let backingFieldType = try #require(sema.symbols.propertyType(for: backingField))

        #expect(className(of: declaredType, sema: sema, interner: ctx.interner) == ["kotlin", "collections", "List"])
        #expect(sema.types.renderType(declaredType).contains("Any"))
        #expect(className(of: backingFieldType, sema: sema, interner: ctx.interner) == ["kotlin", "collections", "MutableList"])
        #expect(sema.types.renderType(backingFieldType).contains("String"))
        #expect(ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    private func className(
        of type: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> [String]? {
        guard case let .classType(classType) = sema.types.kind(of: type),
              let symbol = sema.symbols.symbol(classType.classSymbol)
        else {
            return nil
        }
        return symbol.fqName.map(interner.resolve)
    }

    private func makeContext(_ source: String) -> CompilationContext {
        TestStdlibCache.shared.prepare()
        return makeContextFromSource(source, allowDefaultStdlibLibrary: true)
    }
}
