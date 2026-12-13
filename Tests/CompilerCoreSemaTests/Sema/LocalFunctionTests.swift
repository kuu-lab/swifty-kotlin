@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct LocalFunctionOptInTests {
    @Test(arguments: [false, true])
    func bundledIoLocalExtensionsInheritOnlyEnclosingOptIn(usingKklib: Bool) throws {
        let source = """
        import kotlinx.io.*

        class BRC { suspend fun go() {} }

        @OptIn(InternalIoApi::class)
        private suspend fun BRC.outer() {
            fun Source.innerA(): Int = buffer.hashCode()
            suspend fun Source.innerB(): Int = buffer.hashCode()
        }

        @OptIn(InternalIoApi::class)
        private fun outer(src: Source): Int {
            fun inner(): Int = src.buffer.hashCode()
            return inner()
        }
        private suspend fun sibling(src: Source) {
            fun Source.unoptedA(): Int = buffer.hashCode()
            suspend fun Source.unoptedB(): Int = buffer.hashCode()
        }
        """
        let context = try semaContext(source, usingKklib: usingKklib)
        let diagnostics = userDiagnostics(in: context)
        let optInDiagnostics = diagnostics.filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }
        #expect(optInDiagnostics.count == 2, "\(diagnostics)")
        let siblingStart = try #require(source.range(of: "private suspend fun sibling")).lowerBound
        let siblingOffset = source.utf8.distance(from: source.startIndex, to: siblingStart)
        #expect(optInDiagnostics.allSatisfy {
            $0.severity == .error && $0.message.contains("kotlinx.io.InternalIoApi")
                && ($0.primaryRange?.start.offset ?? -1) >= siblingOffset
        }, "Only the unopted sibling's local functions should require opt-in: \(diagnostics)")
        #expect(diagnostics.filter { $0.severity == .error }.count == 2, "\(diagnostics)")
    }

    @Test(arguments: ["@OptIn(LocalMarker::class)", "@LocalMarker"])
    func optInIsTransitiveThroughPlainAndExtensionLocalFunctions(annotation: String) throws {
        let source = """
        @RequiresOptIn
        annotation class LocalMarker
        interface Src { @LocalMarker val value: Int }

        \(annotation)
        fun Src.outer(src: Src): Int {
            fun middle(): Int {
                fun Src.leaf(): Int = value
                return src.leaf()
            }
            fun Src.extensionMiddle(): Int {
                fun Src.extensionLeaf(): Int = value
                return extensionLeaf()
            }
            return middle() + src.extensionMiddle()
        }
        """
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let context = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = context.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(context)
        #expect(userDiagnostics(in: context).filter { $0.severity == .error }.isEmpty,
                "\(context.diagnostics.diagnostics)")
    }

    private func semaContext(_ source: String, usingKklib: Bool) throws -> CompilationContext {
        if usingKklib {
            TestStdlibCache.shared.prepare()
            let artifactPath = try #require(CompilerOptions.defaultStdlibLibraryPath)
            #expect(FileManager.default.fileExists(atPath: artifactPath))
        }
        let context = try CompilerTestSupport.semaContext(from: source, includeStdlib: true, allowDefaultStdlibLibrary: usingKklib)
        return context
    }

    private func userDiagnostics(in context: CompilationContext) -> [Diagnostic] {
        context.diagnostics.diagnostics.filter { diagnostic in
            diagnostic.primaryRange.map {
                context.sourceManager.origin(of: $0.start.file) == .user
            } == true
        }
    }
}

@Suite
struct LocalFunctionReturnTypeTests {
    @Test(arguments: [
        "fun value(): Int = \"wrong\"",
        "fun value(): Int = false",
        "fun value(): Int = { 1 }",
        "fun value(): Int = null",
        "fun value(): Unit = 1",
        "fun value(): Unit = { 1 }",
        "fun <T> value(): T = 1",
        "suspend fun value(): Int = false",
    ])
    func rejectsMismatchedExplicitReturnType(declaration: String) throws {
        let diagnostics = try check("fun main() { \(declaration)\n}")
        #expect(diagnostics.contains { $0.severity == .error && $0.code == "KSWIFTK-SEMA-0469" }, "\(diagnostics)")
    }

    @Test(arguments: [
        "fun value(): Long = 1",
        "fun value(): Int? = null",
        "fun value() = null",
        "fun empty() {}\nfun value(): Unit = empty()",
        "fun value(): Unit { 1 }",
        "fun <T> value(x: T): T = x",
        "fun value(): Int = return 1",
        "suspend fun value(): Int = 1",
        "fun value(): () -> Int = { 1 }",
    ])
    func preservesCompatibleAndInferredReturnTypes(declaration: String) throws {
        let diagnostics = try check("fun main() { \(declaration)\n}")
        #expect(!diagnostics.contains { $0.severity == .error }, "\(diagnostics)")
    }

    @Test(arguments: [
        ("IntRange", "1..3", false),
        ("LongRange", "1L..3L", false),
        ("CharRange", "'a'..'c'", false),
        ("LongRange", "1..3", true),
    ])
    func rangeReturnRequiresMatchingElementType(type: String, body: String, rejects: Bool) throws {
        // Minimal nominal shells keep this a frontend test; primitive range
        // expressions use the same element-type binding as bundled ranges.
        let diagnostics = try check("""
        package kotlin.ranges
        class IntRange
        class LongRange
        class CharRange
        fun main() {
            fun value(): \(type) = \(body)
        }
        """)
        #expect(diagnostics.contains { $0.severity == .error } == rejects, "\(diagnostics)")
        if rejects {
            #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-0469" }, "\(diagnostics)")
        }
    }

    private func check(_ source: String) throws -> [Diagnostic] {
        var diagnostics: [Diagnostic] = []
        try withTemporaryFile(contents: source) { path in
            let context = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(context)
            diagnostics = context.diagnostics.diagnostics
        }
        return diagnostics
    }
}

@Suite
struct LocalFunctionValueNameCollisionTests {
    /// KUU-2193: a same-named value remains visible as an argument while
    /// call-position lookup considers every local function overload.
    @Test
    func sameNamedValueAndLocalFunctionUseSeparateCallAndValueLookups() throws {
        let ctx = try kirContext(from: """
        fun probe(): String {
            var s = ""
            var foo = "O"
            fun foo(value: String) { s += value }
            fun foo() { foo("K") }
            foo(foo)
            foo()
            return s
        }
        """, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let fooSymbols = ast.arena.exprs.indices.compactMap { index -> SymbolID? in
            guard case let .localFunDecl(name, _, _, _, _, _, _, _, _) = ast.arena.exprs[index],
                  name == ctx.interner.intern("foo")
            else {
                return nil
            }
            return sema.bindings.identifierSymbols[ExprID(rawValue: Int32(index))]
        }
        #expect(fooSymbols.count == 2)

        let fooCalls = sema.bindings.callBindings.values.filter { fooSymbols.contains($0.chosenCallee) }
        #expect(fooCalls.count == 3)
        let callsByArity = Dictionary(grouping: fooCalls) { binding in
            sema.symbols.functionSignature(for: binding.chosenCallee)?.parameterTypes.count ?? -1
        }
        #expect(callsByArity[0]?.count == 1)
        #expect(callsByArity[1]?.count == 2)
    }

    /// KUU-3210: a value parameter sharing the local function's own name
    /// shadows it in value position — `a` in `fun a(a: Any) = a === 1.1`
    /// binds to the parameter, not the function (JetBrains kt36952).
    @Test
    func localFunctionParameterShadowsFunctionNameInValuePosition() throws {
        let ctx = try kirContext(from: """
        fun box(): String {
            fun a(a: Any) = a === 1.1 is Double
            return if (a(true)) "OK" else "Fail"
        }
        """, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let aName = ctx.interner.intern("a")
        let aFunSymbol = try #require(ast.arena.exprs.indices.compactMap { index -> SymbolID? in
            guard case let .localFunDecl(name, _, _, _, _, _, _, _, _) = ast.arena.exprs[index],
                  name == aName
            else {
                return nil
            }
            return sema.bindings.identifierSymbols[ExprID(rawValue: Int32(index))]
        }.first)
        let aParamSymbol = try #require(
            sema.symbols.functionSignature(for: aFunSymbol)?.valueParameterSymbols.first
        )
        // The `a === 1.1` operand binds to the parameter, not the function.
        let parameterBoundRefs = ast.arena.exprs.indices.filter { index in
            guard case let .nameRef(name, _) = ast.arena.exprs[index],
                  name == aName
            else {
                return false
            }
            return sema.bindings.identifierSymbols[ExprID(rawValue: Int32(index))] == aParamSymbol
        }
        #expect(parameterBoundRefs.count == 1)
        // The `a(true)` call still resolves to the function itself.
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == aFunSymbol })
    }

    /// KUU-3210: a function-typed parameter sharing the local function's own
    /// name also shadows it in call position — `f()` in
    /// `fun f(f: () -> String) = f()` invokes the parameter, matching kotlinc.
    @Test
    func localFunctionParameterShadowsFunctionNameInCallPosition() throws {
        let ctx = try kirContext(from: """
        fun apply(): String {
            fun f(f: () -> String) = f()
            return f({ "OK" })
        }
        """, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let fName = ctx.interner.intern("f")
        let fFunSymbol = try #require(ast.arena.exprs.indices.compactMap { index -> SymbolID? in
            guard case let .localFunDecl(name, _, _, _, _, _, _, _, _) = ast.arena.exprs[index],
                  name == fName
            else {
                return nil
            }
            return sema.bindings.identifierSymbols[ExprID(rawValue: Int32(index))]
        }.first)
        let fParamSymbol = try #require(
            sema.symbols.functionSignature(for: fFunSymbol)?.valueParameterSymbols.first
        )
        // The inner `f()` callee binds to the parameter; only the outer
        // `f({ "OK" })` call chooses the function itself.
        let parameterBoundRefs = ast.arena.exprs.indices.filter { index in
            guard case let .nameRef(name, _) = ast.arena.exprs[index],
                  name == fName
            else {
                return false
            }
            return sema.bindings.identifierSymbols[ExprID(rawValue: Int32(index))] == fParamSymbol
        }
        #expect(parameterBoundRefs.count == 1)
        #expect(sema.bindings.callBindings.values.filter { $0.chosenCallee == fFunSymbol }.count == 1)
    }

    /// KUU-3210: the function's own name stays reachable through the lexical
    /// scope, so ordinary recursion in the body still resolves.
    @Test
    func localFunctionRecursionStillResolvesThroughScope() throws {
        let ctx = try kirContext(from: """
        fun countdown(n: Int): Int {
            fun cd(k: Int): Int = if (k <= 0) 0 else cd(k - 1)
            return cd(n)
        }
        """, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let cdName = ctx.interner.intern("cd")
        let cdSymbol = try #require(ast.arena.exprs.indices.compactMap { index -> SymbolID? in
            guard case let .localFunDecl(name, _, _, _, _, _, _, _, _) = ast.arena.exprs[index],
                  name == cdName
            else {
                return nil
            }
            return sema.bindings.identifierSymbols[ExprID(rawValue: Int32(index))]
        }.first)
        // Both `cd(n)` and the recursive `cd(k - 1)` choose the local function.
        let cdCalls = sema.bindings.callBindings.values.filter { $0.chosenCallee == cdSymbol }
        #expect(cdCalls.count == 2)
    }
}

/// KUU-1355: a bare `::name` reference can never denote a local variable or
/// value parameter — kotlinc rejects them with "references to variables
/// aren't supported yet". Local variables are simply invisible to `::`
/// resolution rather than shadowing for it, so a same-named top-level or
/// member property still binds the reference, and local *functions* remain
/// valid targets. Pinning this contract keeps the rejection from being
/// "fixed" into an extension Kotlin does not have, and keeps the legal forms
/// from being rejected together with it.
@Suite
struct LocalVariableCallableReferenceTests {

    // MARK: - Local variables are not valid `::` targets

    @Test func testBareCallableRefRejectsLocalVar() throws {
        let ctx = try semaContext(from: """
        fun main() {
            var nm = 3
            val p = ::nm
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0022", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0022", in: ctx)
    }

    @Test func testBareCallableRefRejectsLocalVal() throws {
        let ctx = try semaContext(from: """
        fun main() {
            val nm = 3
            val p = ::nm
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0022", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0022", in: ctx)
    }

    @Test func testBareCallableRefRejectsParameter() throws {
        let ctx = try semaContext(from: """
        fun takesParam(x: Int) {
            val p = ::x
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0022", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0022", in: ctx)
    }

    // MARK: - Locals are invisible to `::`, they do not shadow for it

    @Test func testBareCallableRefBindsTopLevelPropertyShadowedByLocal() throws {
        let ctx = try semaContext(from: """
        var shadowed = 1
        fun main() {
            var shadowed = 9
            val p = ::shadowed
        }
        """, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        try #require(errors.isEmpty, "Unexpected diagnostics: \(errors)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let callableRefExprID = try #require(firstExprID(in: ast) { _, expr in
            if case .callableRef = expr { return true }
            return false
        })
        let topLevelSymbol = try #require(sema.symbols.allSymbols().first(where: { symbol in
            guard symbol.kind == .property, symbol.name == ctx.interner.intern("shadowed") else { return false }
            let parentKind = sema.symbols.parentSymbol(for: symbol.id).flatMap { sema.symbols.symbol($0)?.kind }
            return parentKind == .package || parentKind == nil
        })?.id)
        #expect(
            sema.bindings.identifierSymbols[callableRefExprID] == topLevelSymbol,
            "`::shadowed` must bind the top-level property the local variable shadows"
        )
    }

    @Test func testBareCallableRefBindsMemberPropertyShadowedByLocal() throws {
        let ctx = try semaContext(from: """
        class C {
            var nm = 0
            fun f() {
                var nm = 1
                val p = ::nm
            }
        }
        """, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        try #require(errors.isEmpty, "Unexpected diagnostics: \(errors)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let callableRefExprID = try #require(firstExprID(in: ast) { _, expr in
            if case .callableRef = expr { return true }
            return false
        })
        let memberSymbol = try #require(sema.symbols.allSymbols().first(where: { symbol in
            guard symbol.kind == .property, symbol.name == ctx.interner.intern("nm") else { return false }
            return sema.symbols.parentSymbol(for: symbol.id).flatMap { sema.symbols.symbol($0)?.kind } == .class
        })?.id)
        #expect(
            sema.bindings.identifierSymbols[callableRefExprID] == memberSymbol,
            "`::nm` must bind the member property the local variable shadows"
        )
    }

    // MARK: - Local functions stay referenceable

    @Test func testBareCallableRefToLocalFunctionStillWorks() throws {
        let ctx = try semaContext(from: """
        fun main() {
            fun localFn() = 1
            val f = ::localFn
        }
        """, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        try #require(errors.isEmpty, "Unexpected diagnostics: \(errors)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let callableRefExprID = try #require(firstExprID(in: ast) { _, expr in
            if case .callableRef = expr { return true }
            return false
        })
        let localFnSymbol = try #require(sema.symbols.allSymbols().first(where: { symbol in
            symbol.kind == .function && symbol.name == ctx.interner.intern("localFn")
        })?.id)
        #expect(
            sema.bindings.identifierSymbols[callableRefExprID] == localFnSymbol,
            "`::localFn` must bind the local function symbol"
        )
    }
}

@Suite
struct LocalRedeclarationTests {
    @Test
    func sameScopeLocalValuesAndClassifiersCannotRedeclareNames() throws {
        let source = """
        fun duplicateVals() {
            val x = 1
            val x = 2
        }
        fun duplicateValAndVar() {
            val x = 1
            var x = 2
        }
        fun duplicateVarAndVal() {
            var x = 1
            val x = 2
        }
        fun duplicateValueAndClass() {
            val Local = 1
            class Local
        }
        """

        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0001", atLeast: true)], includeStdlib: false, allowDefaultStdlibLibrary: false)

        let conflicts = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0001" && $0.message.contains("Conflicting local declarations")
        }
        #expect(conflicts.count == 4, "Expected one diagnostic for each redeclaration, got \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func nestedShadowingAndLocalFunctionNameSharingRemainValid() throws {
        let source = """
        fun main() {
            val x = 1
            if (true) {
                val x = 2
            }
            fun x() = 2
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: false, allowDefaultStdlibLibrary: false)

        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func separateTopLevelAccessorBodiesHaveIndependentLocalScopes() throws {
        let source = """
        val first: Int
            get() {
                val value = 1
                return value
            }
        val second: Int
            get() {
                val value = 2
                return value
            }
        """

        let ctx = try semaContext(from: source, includeStdlib: false, allowDefaultStdlibLibrary: false)

        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}
