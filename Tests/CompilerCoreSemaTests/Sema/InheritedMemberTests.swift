#if canImport(Testing)
@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct InheritedMemberExtensionOperatorTests {
    @Test
    func inheritedInterfaceMemberExtensionOperatorResolves() throws {
        let source = """
        package kuu2322

        interface Tag {
            operator fun String.unaryPlus() {}
        }

        class HtmlTag : Tag

        fun HtmlTag.render(content: String) {
            +content
            content.unaryPlus()
        }

        class OverridingHtmlTag : Tag {
            override operator fun String.unaryPlus() {}
        }

        fun OverridingHtmlTag.render(content: String) { +content }
        """

        let ctx = try kirContext(from: [source], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let tagSymbol = try #require(
            sema.symbols.lookup(fqName: ["kuu2322", "Tag"].map(interner.intern))
        )
        let overrideSymbol = try #require(
            sema.symbols.lookup(fqName: ["kuu2322", "OverridingHtmlTag"].map(interner.intern))
        )
        let inheritedOperator = try #require(
            sema.symbols.lookup(fqName: ["kuu2322", "Tag", "unaryPlus"].map(interner.intern))
        )
        let overrideOperator = try #require(
            sema.symbols.lookup(fqName: ["kuu2322", "OverridingHtmlTag", "unaryPlus"].map(interner.intern))
        )

        let unaryExpressions = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .unaryExpr(op, _, range) = expression,
                  op == .unaryPlus,
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath()
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(unaryExpressions.count == 2)
        let bindings = try unaryExpressions.map { try #require(sema.bindings.callBindings[$0]) }
        #expect(bindings[0].chosenCallee == inheritedOperator)
        #expect(sema.symbols.memberExtensionOwnerSymbol(for: bindings[0].chosenCallee) == tagSymbol)
        #expect(bindings[1].chosenCallee == overrideOperator)
        #expect(sema.symbols.memberExtensionOwnerSymbol(for: bindings[1].chosenCallee) == overrideSymbol)
    }

    @Test
    func topLevelOperatorStillResolves() throws {
        let source = """
        package kuu2322top

        operator fun String.unaryPlus() {}
        fun topLevel(content: String) { +content }
        """

        let ctx = try kirContext(from: [source], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func unrelatedOrNonOperatorMemberExtensionsDoNotSatisfyUnaryOperator() throws {
        let source = """
        package kuu2322negative

        interface WrongReceiverTag {
            operator fun Int.unaryPlus() {}
        }
        class WrongReceiverHtmlTag : WrongReceiverTag

        interface NonOperatorTag {
            fun String.unaryPlus() {}
        }
        class NonOperatorHtmlTag : NonOperatorTag

        fun WrongReceiverHtmlTag.render(content: String) { +content }
        fun NonOperatorHtmlTag.render(content: String) { +content }
        """

        let ctx = try semaContext(from: [source], expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], includeStdlib: false)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter {
            $0.code == "KSWIFTK-SEMA-0002" && $0.severity == .error
        }
        #expect(errors.count == 2, "Expected both invalid operators to be rejected: \(errors)")
    }

    @Test
    func inheritedInterfaceMemberExtensionBinaryOperatorResolves() throws {
        let source = """
        package kuu4420

        interface Ring<T> {
            operator fun T.plus(arg: T): T = arg
            operator fun T.times(arg: T): T = arg
        }

        class V(val x: Int)

        class VRing : Ring<V> {
            override operator fun V.plus(arg: V): V = arg
            override operator fun V.times(arg: V): V = arg

            fun combine(a: V, b: V): V = a + b
            fun scale(a: V, b: V): V = a * b
        }

        fun <T> Ring<T>.genericCombine(a: T, b: T): T = a + b
        fun <T> Ring<T>.genericScale(a: T, b: T): T = a * b
        """

        let ctx = try kirContext(from: [source], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let ringSymbol = try #require(
            sema.symbols.lookup(fqName: ["kuu4420", "Ring"].map(interner.intern))
        )
        let vringSymbol = try #require(
            sema.symbols.lookup(fqName: ["kuu4420", "VRing"].map(interner.intern))
        )

        let binaryExpressions = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .binary(op, _, _, range) = expression,
                  [.add, .multiply].contains(op),
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath()
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(binaryExpressions.count == 4)
        let bindings = try binaryExpressions.map { try #require(sema.bindings.callBindings[$0]) }
        // Member lookups resolve the innermost applicable member extension:
        // VRing's overrides inside its own members, Ring's declarations in
        // the generic extension functions.
        #expect(sema.symbols.memberExtensionOwnerSymbol(for: bindings[0].chosenCallee) == vringSymbol)
        #expect(sema.symbols.memberExtensionOwnerSymbol(for: bindings[1].chosenCallee) == vringSymbol)
        #expect(sema.symbols.memberExtensionOwnerSymbol(for: bindings[2].chosenCallee) == ringSymbol)
        #expect(sema.symbols.memberExtensionOwnerSymbol(for: bindings[3].chosenCallee) == ringSymbol)
        #expect(bindings.allSatisfy {
            sema.symbols.symbol($0.chosenCallee)?.flags.contains(.operatorFunction) == true
        })
    }

    @Test
    func memberExtensionOperatorDoesNotShadowPackageExtensionForOtherReceivers() throws {
        let source = """
        package kuu4420shadow

        interface Ring<T> {
            operator fun T.plus(arg: T): T
        }

        class Foo
        operator fun Foo.plus(arg: Foo): Foo = arg

        class IntRing : Ring<Int> {
            override operator fun Int.plus(arg: Int): Int = arg

            // `Int.plus` member extension must not capture `Foo` operands.
            fun combine(a: Foo, b: Foo): Foo = a + b
        }

        // The generic `T.plus` member extension is permissively collected for
        // `Foo` operands but must lose viability to the package extension.
        fun <T> Ring<T>.genericShadow(a: Foo, b: Foo): Foo = a + b
        """

        let ctx = try kirContext(from: [source], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let packagePlus = try #require(
            sema.symbols.lookup(fqName: ["kuu4420shadow", "plus"].map(interner.intern))
        )
        let binaryExpressions = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .binary(.add, _, _, range) = expression,
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath()
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(binaryExpressions.count == 2)
        for expr in binaryExpressions {
            let binding = try #require(sema.bindings.callBindings[expr])
            #expect(binding.chosenCallee == packagePlus)
        }
    }

    @Test
    func memberExtensionCompoundAssignResolvesThroughBinaryOperator() throws {
        let source = """
        package kuu4420assign

        interface Ring<T> {
            operator fun T.plus(arg: T): T
        }

        fun <T> Ring<T>.accumulate(a: T, b: T): T {
            var sum = a
            sum += b
            return sum
        }
        """

        let ctx = try kirContext(from: [source], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let ringSymbol = try #require(
            sema.symbols.lookup(fqName: ["kuu4420assign", "Ring"].map(interner.intern))
        )
        let ast = try #require(ctx.ast)
        let assignExpressions = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .compoundAssign(_, _, _, range) = expression,
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath()
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        let binding = try #require(assignExpressions.first.flatMap { sema.bindings.callBindings[$0] })
        #expect(sema.symbols.memberExtensionOwnerSymbol(for: binding.chosenCallee) == ringSymbol)
    }
}

@Suite
struct InheritedFunInterfaceSamTests {
    private func context(_ source: String) -> CompilationContext {
        TestStdlibCache.shared.prepare()
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [path], includeStdlib: true, stdlibLibraryPath: CompilerOptions.defaultStdlibLibraryPath,
            allowDefaultStdlibLibrary: false
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    @Test
    func inheritedSingleAbstractFunctionIsSam() throws {
        let ctx = context("""
        interface Base<T> { fun run(x: T): String }
        fun interface Derived : Base<Int>
        fun interface Redeclared : Base<String> { override fun run(x: String): String }
        fun main() {
            val d = Derived { it.toString() }
            val r = Redeclared { it + "?" }
            println(d.run(1) + r.run("a"))
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func suspendFunctionTypeSupertypeProvidesInheritedSamMethod() throws {
        let ctx = context("""
        fun interface Foo<P> : suspend (P) -> Unit
        fun make(): Foo<Int> = Foo<Int> { }
        class FooImpl<T> : Foo<T> {
            override suspend fun invoke(p1: T) {}
        }
        fun <P> create2(foo: FooImpl<P>): Foo<P> = foo
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let fooSymbol = try #require(ctx.symbol("Foo"))
        let method = try #require(TypeCheckHelpers().effectiveSamAbstractMethod(
            for: fooSymbol,
            symbols: sema.symbols,
            types: sema.types
        ))
        let methodSignature = try #require(sema.symbols.functionSignature(for: method))
        #expect(methodSignature.isSuspend)

        let fooIntType = sema.types.make(.classType(ClassType(
            classSymbol: fooSymbol,
            args: [.invariant(sema.types.intType)],
            nullability: .nonNull
        )))
        let samType = try #require(TypeCheckHelpers().samFunctionType(for: fooIntType, sema: sema))
        #expect(samType.isSuspend)
        #expect(samType.params == [sema.types.intType])
        #expect(samType.returnType == sema.types.unitType)

        let suspendFunctionType = sema.types.make(.functionType(FunctionType(
            params: [sema.types.intType],
            returnType: sema.types.unitType,
            isSuspend: true
        )))
        let regularFunctionType = sema.types.make(.functionType(FunctionType(
            params: [sema.types.intType],
            returnType: sema.types.unitType
        )))
        #expect(sema.types.isSubtype(fooIntType, suspendFunctionType))
        #expect(!sema.types.isSubtype(fooIntType, regularFunctionType))
    }

    @Test
    func functionTypeSupertypeContributesSyntheticInvokeToSam() throws {
        let ctx = context("""
        fun interface Foo : () -> Int
        fun main() {
            val foo = Foo { 42 }
            println(foo.invoke())
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func explicitAnyToStringOverrideIsSam() throws {
        let ctx = context("""
        fun interface SomeFun { override fun toString(): String }
        fun box(): String {
            val x = SomeFun { "OK" }
            return x.toString()
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func explicitAnyToStringAndAnotherAbstractFunctionIsRejected() throws {
        let ctx = context("""
        fun interface SomeFun {
            override fun toString(): String
            fun run()
        }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0406" })
    }

    @Test
    func inheritedSecondAbstractFunctionIsRejected() throws {
        let ctx = makeContextFromSource("""
        interface A { fun a() }
        interface B { fun b() }
        fun interface Bad : A, B
        fun main() {}
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0406" })
    }

    /// KUU-4360: an intermediate interface's abstract `override` re-declares
    /// the base SAM method — both collapse into a single requirement.
    @Test
    func inheritedAbstractOverrideChainIsSam() throws {
        let ctx = context("""
        interface RG { fun next(): Int }
        class Ch(val s: String)
        fun interface Sampler<out T> { fun sample(g: RG): T }
        interface B : Sampler<Ch> { override fun sample(g: RG): Ch }
        fun interface N : B
        fun main() {
            val n = N { g -> Ch("x") }
            println(n.sample(RGImpl()).s)
        }
        class RGImpl : RG { override fun next(): Int = 1 }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected: \(ctx.diagnostics.diagnostics)")
    }

    /// KUU-4360: the collapse must compare signatures after substituting the
    /// intermediate supertype's type arguments — `sample(x: T)` and its
    /// `sample(x: CharSequence)` re-declaration are one requirement.
    @Test
    func substitutedSignatureOverrideChainIsSam() throws {
        let ctx = context("""
        fun interface Sam4<T> { fun sample(x: T): Int }
        interface B4 : Sam4<CharSequence> { override fun sample(x: CharSequence): Int }
        fun interface N4 : B4
        fun main() {}
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected: \(ctx.diagnostics.diagnostics)")
    }

    /// KUU-4360: the same abstract signature arriving through two unrelated
    /// super-interfaces is a single requirement on the JVM too.
    @Test
    func diamondSameSignatureIsSam() throws {
        let ctx = context("""
        fun interface I { fun f() }
        fun interface J { fun f() }
        fun interface K : I, J
        fun main() {
            val k = K { println("hi") }
            k.f()
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected: \(ctx.diagnostics.diagnostics)")
    }

    /// Same-name members that do not override each other stay distinct
    /// requirements — the interface must still be rejected.
    @Test
    func inheritedOverloadIsRejected() throws {
        let ctx = makeContextFromSource("""
        fun interface I { fun f() }
        interface J { fun f(x: Int) }
        fun interface K : I, J
        fun main() {}
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0406" })
    }

    /// A concrete own override satisfies the inherited requirement entirely,
    /// leaving zero abstract functions — kotlinc rejects this shape too.
    @Test
    func concreteOverrideLeavesNoSamIsRejected() throws {
        let ctx = makeContextFromSource("""
        interface I { fun f() }
        fun interface M : I { override fun f() {} }
        fun main() {}
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0406" })
    }
}
#endif
