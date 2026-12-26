#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension CompilerCoreTests {

    @Test func testImportsAndExtensionResolutionSema() throws {
        let sources: [String] = [
            // testCallRejectsSpreadForNonVarargParameter
            """
            package sample0
                    fun take(x: Int) = x
                    fun use() = take(*1)

            """,

            // testSemaAllowsOverloadedTopLevelFunctionsWithoutDuplicateDiagnostic
            """
            package sample1
                    fun pick(x: Int) = x
                    fun pick(x: String) = x
                    fun use() = pick(1)

            """,

            // testUnqualifiedCallPrefersImplicitReceiverMemberOverForeignExtension
            """
            package sample2
                    class Counter(var value: Int) {
                        fun compareAndSet(expected: Int, newValue: Int): Boolean = true
                    }
                    class Flag(var raised: Boolean)
                    fun Flag.compareAndSet(expected: Boolean, newValue: Boolean): Boolean = true
                    fun Counter.bump(): Boolean = compareAndSet(value, value + 1)

            """,

            // testInferredExpressionBodyReturnTypeCanFlowIntoTypedCall
            """
            package sample3
                    fun foo() = 1
                    fun takesInt(a: Int) = a
                    fun bar() = takesInt(foo())

            """,

            // testSemaResolvesNullableReceiverExtensionWithoutSafeCall
            """
            package sample4
                    fun String?.isNullOrEmpty(): Boolean = this == null || this.length == 0

                    fun useNullableReceiver(s: String?): Int {
                        val fromNullable = s.isNullOrEmpty()
                        val fromNullLiteral = null.isNullOrEmpty()
                        return if (fromNullable || fromNullLiteral) 1 else 0
                    }

            """,

            // testSemaResolvesUnqualifiedExtensionCallWithImplicitReceiver
            """
            package sample5
                    fun String.ext() = 1
                    fun String.wrap() = ext()

            """,

            // testGenericIdentityFunctionIsInferredAtCallSite
            """
            package sample6
                    fun <T> id(x: T): T = x
                    fun takesInt(a: Int) = a
                    fun main() = takesInt(id(1))

            """,

            // testGenericConstraintFailureReportsTypeDiagnostic
            """
            package sample7
                    fun <T> id(x: T): T = x
                    fun bad(): Boolean = id(1)

            """,

            // testImportAliasUnresolvedPathDiagnostic
            """
            package sample8
                    package app
                    import nonexistent.Thing as X
                    fun use() = 1

            """,

            // testImportAliasEmptyAliasNameIsIgnored
            """
            package sample9
                    package app
                    import kotlin.io.println as
                    fun use() = 1

            """
        ]

        let ctx = try semaContext(from: sources, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], includeStdlib: true)

        // testCallRejectsSpreadForNonVarargParameter

        do {
            let sample0Path = ctx.inputPath()
            let sampleDiags = diagnosticsForPath(sample0Path, in: ctx)


                    assertHasDiagnostic("KSWIFTK-SEMA-0002", in: sampleDiags)

        }
        // testSemaAllowsOverloadedTopLevelFunctionsWithoutDuplicateDiagnostic

        do {
            let sample1Path = ctx.inputPath(1)
            let sampleDiags = diagnosticsForPath(sample1Path, in: ctx)


                    assertNoDiagnostic("KSWIFTK-SEMA-0001", in: sampleDiags)
                    assertNoDiagnostic("KSWIFTK-SEMA-0002", in: sampleDiags)

        }
        // testUnqualifiedCallPrefersImplicitReceiverMemberOverForeignExtension

        do {
            let sample2Path = ctx.inputPath(2)
            let sampleDiags = diagnosticsForPath(sample2Path, in: ctx)


                    assertNoDiagnostic("KSWIFTK-SEMA-0002", in: sampleDiags)
                    assertNoDiagnostic("KSWIFTK-SEMA-0023", in: sampleDiags)

        }
        // testInferredExpressionBodyReturnTypeCanFlowIntoTypedCall

        do {
            let sample3Path = ctx.inputPath(3)
            let sampleDiags = diagnosticsForPath(sample3Path, in: ctx)


                    assertNoDiagnostic("KSWIFTK-SEMA-0002", in: sampleDiags)

        }
        // testSemaResolvesNullableReceiverExtensionWithoutSafeCall

        do {
            let sample4Path = ctx.inputPath(4)
            let sampleDiags = diagnosticsForPath(sample4Path, in: ctx)


                    assertNoDiagnostic("KSWIFTK-SEMA-0002", in: sampleDiags)
                    assertNoDiagnostic("KSWIFTK-SEMA-0024", in: sampleDiags)
                    assertNoDiagnostic("KSWIFTK-SEMA-0051", in: sampleDiags)
                    assertNoDiagnostic("KSWIFTK-TYPE-0001", in: sampleDiags)

        }
        // testSemaResolvesUnqualifiedExtensionCallWithImplicitReceiver

        do {
            let sample5Path = ctx.inputPath(5)
            let sampleDiags = diagnosticsForPath(sample5Path, in: ctx)


                    assertNoDiagnostic("KSWIFTK-SEMA-0002", in: sampleDiags)

        }
        // testGenericIdentityFunctionIsInferredAtCallSite

        do {
            let sample6Path = ctx.inputPath(6)
            let sampleDiags = diagnosticsForPath(sample6Path, in: ctx)


                    assertNoDiagnostic("KSWIFTK-SEMA-0002", in: sampleDiags)

        }
        // testGenericConstraintFailureReportsTypeDiagnostic

        do {
            let sample7Path = ctx.inputPath(7)
            let sampleDiags = diagnosticsForPath(sample7Path, in: ctx)


                    assertHasDiagnostic("KSWIFTK-TYPE-0001", in: sampleDiags)
                    assertNoDiagnostic("KSWIFTK-SEMA-0002", in: sampleDiags)

        }
        // testImportAliasUnresolvedPathDiagnostic

        do {
            let sample8Path = ctx.inputPath(8)
            let sampleDiags = diagnosticsForPath(sample8Path, in: ctx)


                    assertHasDiagnostic("KSWIFTK-SEMA-UNRESOLVED-IMPORT", in: sampleDiags)

        }
        // testImportAliasEmptyAliasNameIsIgnored

        do {
            let sample9Path = ctx.inputPath(9)
            let sampleDiags = diagnosticsForPath(sample9Path, in: ctx)


                    // Parser should insert missing token; alias with empty name is skipped
                    assertNoDiagnostic("KSWIFTK-SEMA-0022", in: sampleDiags)
                    assertNoDiagnostic("KSWIFTK-SEMA-0023", in: sampleDiags)

        }
    }


    @Test func testBuildASTParsesExtensionFunctionReceiverType() throws {
        let source = """
        fun String.echo(): String = this
        """
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runFrontend(ctx)

        let ast = try #require(ctx.ast)
        let firstFile = try #require(ast.files.first)
        let firstDeclID = try #require(firstFile.topLevelDecls.first)
        let decl = try #require(ast.arena.decl(firstDeclID))
        guard case let .funDecl(funDecl) = decl else {
            Issue.record("Expected function declaration")
            return
        }

        #expect(funDecl.name != .invalid)
        let receiverTypeID = try #require(funDecl.receiverType)
        let receiverType = try #require(ast.arena.typeRef(receiverTypeID))
        if case let .named(path, _, nullable) = receiverType {
            #expect(!(nullable))
            #expect(path.count == 1)
            #expect(path == [KnownCompilerNames(interner: ctx.interner).string])
        } else {
            Issue.record("Expected named receiver type")
        }
    }


    @Test func testBuildASTParsesNullableExtensionFunctionReceiverType() throws {
        let source = """
        fun String?.echoNullable(): String = this ?: ""
        """
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runFrontend(ctx)

        let ast = try #require(ctx.ast)
        let firstFile = try #require(ast.files.first)
        let firstDeclID = try #require(firstFile.topLevelDecls.first)
        let decl = try #require(ast.arena.decl(firstDeclID))
        guard case let .funDecl(funDecl) = decl else {
            Issue.record("Expected function declaration")
            return
        }

        let receiverTypeID = try #require(funDecl.receiverType)
        let receiverType = try #require(ast.arena.typeRef(receiverTypeID))
        if case let .named(path, _, nullable) = receiverType {
            #expect(nullable)
            #expect(path.count == 1)
            #expect(path == [KnownCompilerNames(interner: ctx.interner).string])
        } else {
            Issue.record("Expected named receiver type")
        }
    }


    @Test func testBuildASTParsesClassTypeParameterVariance() throws {
        let source = """
        class Box<out T, in U, V>
        """
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runFrontend(ctx)

        let ast = try #require(ctx.ast)
        let firstFile = try #require(ast.files.first)
        let firstDeclID = try #require(firstFile.topLevelDecls.first)
        let decl = try #require(ast.arena.decl(firstDeclID))
        guard case let .classDecl(classDecl) = decl else {
            Issue.record("Expected class declaration")
            return
        }

        #expect(classDecl.typeParams.count == 3)
        #expect(classDecl.typeParams.map(\.variance) == [.out, .in, .invariant])
        #expect(classDecl.typeParams.map(\.name) == ["T", "U", "V"].map(ctx.interner.intern))
    }


    @Test func testSemaResolvesTopLevelFunctionAcrossFilesInSamePackage() throws {
        let sources = [
            """
            package demo
            fun helper(x: Int) = x
            """,
            """
            package demo
            fun use() = helper(1)
            """,
        ]
        let ctx = try semaContext(from: sources, includeStdlib: true)

        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
    }


    @Test func testSemaResolvesExplicitImportAcrossPackages() throws {
        let sources = [
            """
            package lib
            fun helper(x: Int) = x
            """,
            """
            package app
            import lib.helper
            fun use() = helper(1)
            """,
        ]
        let ctx = try semaContext(from: sources, includeStdlib: true)

        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
    }


    @Test func testExplicitImportWinsOverDefaultImportForSameName() throws {
        let sources = [
            """
            package kotlin.io
            fun pick(x: Int) = "default"
            """,
            """
            package custom.io
            fun pick(x: Int) = 2
            """,
            """
            package app
            import custom.io.pick
            fun use() = pick(1)
            """,
        ]
        let ctx = try semaContext(from: sources, includeStdlib: true)

        let sema = try #require(ctx.sema)
        let useSymbol = try #require(ctx.symbol("app.use"))
        #expect(sema.symbols.symbol(useSymbol)?.kind == .function)
        let useSignature = try #require(sema.symbols.functionSignature(for: useSymbol))
        #expect(useSignature.returnType != sema.types.errorType)

        assertNoDiagnostic("KSWIFTK-SEMA-0003", in: ctx)
    }


    @Test func testImportAliasWildcardDiagnostic() throws {
        let sources = [
            """
            package lib
            fun helper(x: Int) = x
            """,
            """
            package app
            import lib as L
            fun use() = 1
            """,
        ]
        let ctx = try semaContext(from: sources, expecting: [.anySeverity("KSWIFTK-SEMA-0022", atLeast: true)], includeStdlib: true)

        assertHasDiagnostic("KSWIFTK-SEMA-0022", in: ctx)
    }


    @Test func testImportAliasDuplicateDiagnostic() throws {
        let sources = [
            """
            package lib
            class Foo
            class Bar
            """,
            """
            package app
            import lib.Foo as X
            import lib.Bar as X
            fun use() = 1
            """,
        ]
        let ctx = try semaContext(from: sources, expecting: [.anySeverity("KSWIFTK-SEMA-0023", atLeast: true)], includeStdlib: true)

        assertHasDiagnostic("KSWIFTK-SEMA-0023", in: ctx)
    }

    @Test func testFunctionImportAliasSharedNameFormsOverloadSet() throws {
        let sources = [
            """
            package lib
            fun chooseInt(value: Int): Int = value + 1
            fun chooseString(value: String): String = value
            """,
            """
            package app
            import lib.chooseInt as choose
            import lib.chooseString as choose
            fun use() = choose(1) + choose("a").length
            """,
        ]
        let ctx = try semaContext(from: sources, includeStdlib: true)

        assertNoDiagnostic("KSWIFTK-SEMA-0023", in: ctx)
    }


    @Test func testImportAliasResolvesAcrossPackages() throws {
        let sources = [
            """
            package lib
            fun helper(x: Int) = x
            """,
            """
            package app
            import lib.helper as h
            fun use() = h(1)
            """,
        ]
        let ctx = try semaContext(from: sources, includeStdlib: true)

        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
    }


    @Test func testImportAliasReturnTypeIsInferred() throws {
        let sources = [
            """
            package lib
            fun compute(x: Int): Int = x + 1
            """,
            """
            package app
            import lib.compute as calc
            fun use(): Int = calc(5)
            """,
        ]
        let ctx = try semaContext(from: sources, includeStdlib: true)

        let sema = try #require(ctx.sema)
        let useSymbol = try #require(ctx.symbol("app.use"))
        #expect(sema.symbols.symbol(useSymbol)?.kind == .function)
        let useSignature = try #require(sema.symbols.functionSignature(for: useSymbol))
        #expect(useSignature.returnType != sema.types.errorType)
        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
    }


    @Test func testImportAliasMultipleDistinctAliasesInSameFile() throws {
        let sources = [
            """
            package lib
            fun foo(x: Int) = x
            fun bar(x: Int) = x + 1
            """,
            """
            package app
            import lib.foo as f
            import lib.bar as b
            fun use() = f(1) + b(2)
            """,
        ]
        let ctx = try semaContext(from: sources, includeStdlib: true)

        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0023", in: ctx)
    }


    @Test func testImportAliasCoexistsWithNonAliasedImport() throws {
        let sources = [
            """
            package lib
            fun foo(x: Int) = x
            fun bar(x: Int) = x + 1
            """,
            """
            package app
            import lib.foo as f
            import lib.bar
            fun use() = f(1) + bar(2)
            """,
        ]
        let ctx = try semaContext(from: sources, includeStdlib: true)

        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
    }

    @Test func testImplicitReceiverExtensionFallsThroughToStarImportTier() throws {
        // KUU-4276: inside `with(r)`, ordinary name lookup stops at the
        // package tier, so the same-named package extension hides the
        // star-imported applicable overload. When its parameter cannot
        // accept the argument, resolution must continue to the outer tier
        // instead of reporting KSWIFTK-SEMA-0473. The argument is a call
        // expression so the receiver-tower probe defers to the normal path.
        let sources = [
            """
            package lib
            class Receiver
            class Payload(val tag: Int = 0)
            fun Receiver.decorate(p: Payload): Receiver = this
            fun makePayload(): Payload = Payload()
            """,
            """
            package app
            import lib.*
            class Other
            fun Receiver.decorate(o: Other): Receiver = this
            fun use(r: Receiver): Receiver = with(r) { decorate(makePayload()) }
            """,
        ]
        let ctx = try semaContext(from: sources, includeStdlib: true)

        assertNoDiagnostic("KSWIFTK-SEMA-0473", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0003", in: ctx)
    }

}
#endif
