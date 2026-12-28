@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

/// A qualified nested-classifier call (`Contract.Entry(...)`) dispatches the
/// trailing call on the nested classifier itself: a `fun interface` takes its
/// SAM-conversion argument, a classifier with a companion object calls its
/// `invoke`, and a nested `object` calls its own `invoke` — all without
/// requiring the unqualified inherited-classifier lookup (KUU-3662).
@Suite
struct QualifiedNestedClassifierCallTests {
    private func context(_ source: String) throws -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [path], includeStdlib: false,
            stdlibLibraryPath: nil, allowDefaultStdlibLibrary: false
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    private func expectResolves(_ source: String) throws {
        let ctx = try context(source)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected: \(ctx.diagnostics.diagnostics)")
    }

    // MARK: - SAM construction through a qualified fun interface

    @Test
    func qualifiedFunInterfaceSamConstructorResolves() throws {
        try expectResolves("""
        interface Contract { fun interface Entry { fun get(): String } }
        fun value(): Contract.Entry = Contract.Entry { "sam" }
        """)
    }

    @Test
    func qualifiedFunInterfaceSamConstructorResolvesInSubtype() throws {
        // The qualified form is the Kotlin workaround for the inherited
        // interface nested classifier being unreachable by bare name.
        try expectResolves("""
        interface Contract { fun interface Entry { fun get(): String } }
        class Child : Contract { fun value(): Contract.Entry = Contract.Entry { "sam" } }
        """)
    }

    @Test
    func qualifiedFunInterfaceSamConstructorAcceptsCallableReference() throws {
        try expectResolves("""
        interface Contract { fun interface Entry { fun get(): String } }
        fun supply(): String = "ref"
        fun value(): Contract.Entry = Contract.Entry(::supply)
        """)
    }

    // MARK: - Companion invoke through a qualified nested classifier

    @Test
    func qualifiedCompanionInvokeResolves() throws {
        try expectResolves("""
        interface Contract {
            interface Entry {
                companion object { operator fun invoke(text: String): String = "invoke:" + text }
            }
        }
        fun value(): String = Contract.Entry("inner")
        """)
    }

    @Test
    func qualifiedCompanionInvokeResolvesInSubtype() throws {
        try expectResolves("""
        interface Contract {
            interface Entry {
                companion object { operator fun invoke(text: String): String = "invoke:" + text }
            }
        }
        class Child : Contract { fun value(): String = Contract.Entry("inner") }
        """)
    }

    @Test
    func qualifiedCompanionInvokeOnNestedClassResolves() throws {
        try expectResolves("""
        interface Contract {
            class Entry {
                companion object { operator fun invoke(text: String): Entry = Entry() }
            }
        }
        fun value(): Contract.Entry = Contract.Entry("inner")
        """)
    }

    @Test
    func qualifiedCompanionInvokeMemberResolves() throws {
        try expectResolves("""
        interface Contract {
            interface Entry {
                companion object { operator fun invoke(text: String): String = "invoke:" + text }
            }
        }
        fun value(): String = Contract.Entry.Companion.invoke("inner")
        """)
    }

    // MARK: - Nested object invoke

    @Test
    func qualifiedObjectInvokeResolves() throws {
        try expectResolves("""
        interface Contract {
            object Entry { operator fun invoke(text: String): String = "obj:" + text }
        }
        fun value(): String = Contract.Entry("inner")
        """)
    }

    @Test
    func qualifiedObjectZeroArgInvokeResolves() throws {
        // An explicit `()` on a nested `object` invokes `invoke`; it does not
        // read the object itself.
        try expectResolves("""
        interface Contract {
            object Entry { operator fun invoke(): String = "obj" }
        }
        fun value(): String = Contract.Entry()
        """)
    }

    // MARK: - Ordinary nested-class constructors keep working

    @Test
    func qualifiedNestedClassConstructorResolves() throws {
        let ctx = try context("""
        interface Contract {
            class Entry { fun get(): String = "x" }
            class WithValue(val value: Int)
        }
        fun value(): Contract.Entry = Contract.Entry()
        fun withValue(): Contract.WithValue = Contract.WithValue(7)
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var arities: [String: Int] = [:]
        for (index, expression) in ast.arena.exprs.enumerated() {
            guard case let .memberCall(_, name, _, _, _) = expression else { continue }
            let nameText = ctx.interner.resolve(name)
            guard nameText == "Entry" || nameText == "WithValue" else { continue }
            let id = ExprID(rawValue: Int32(index))
            let binding = try #require(sema.bindings.callBinding(for: id))
            #expect(sema.symbols.symbol(binding.chosenCallee)?.kind == .constructor)
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let owner = try #require(ctx.symbol("Contract.\(nameText)"))
            #expect(sema.symbols.parentSymbol(for: binding.chosenCallee) == owner)
            #expect(sema.bindings.isTypeQualifiedConstructorCallExpr(id))
            #expect(sema.bindings.exprType(for: id) == signature.returnType)
            #expect(binding.parameterMapping == (nameText == "Entry" ? [:] : [0: 0]))
            arities[nameText] = signature.parameterTypes.count
        }
        #expect(arities == ["Entry": 0, "WithValue": 1])
    }

    @Test
    func qualifiedNestedObjectReferenceResolves() throws {
        try expectResolves("""
        interface Contract { object Entry { fun get(): String = "x" } }
        fun value(): Contract.Entry = Contract.Entry
        """)
    }
}

@Suite
struct QualifiedNestedConstructorLambdaTests {
    @Test
    func exactReproducerWithoutImport() throws {
        let ctx = try semaContext(from: """
        class A { class B(val xs: List<String>, val f: (String) -> String) }
        fun main() { println(A.B(listOf("a"), { it }).xs.size) }
        """, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")
    }

    @Test(arguments: [
        "A.B(listOf(\"a\"), { it })",
        "A.B(listOf(\"a\"), { s: String -> s })",
        "A.B(listOf(\"a\")) { it }",
        "A.B(f = { it }, xs = listOf(\"a\"))",
        "A.B(listOf(\"a\"), fn)",
        "B(listOf(\"a\"), { it })",
    ])
    func acceptsIssueMatrix(expression: String) throws {
        let ctx = try semaContext(from: """
        import A.B
        class A { class B(val xs: List<String>, val f: (String) -> String) }
        fun main() {
            val fn: (String) -> String = { it }
            println(\(expression).xs.size)
        }
        """, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")
    }

    @Test(arguments: [
        """
        class A { class B(val f: (String) -> String) }
        fun main() { A.B({ it }) }
        """,
        """
        class A { class B(val xs: List<String>) }
        fun main() { A.B(listOf("a")) }
        """,
        """
        class A { class B(val first: (Int) -> Int, val second: (String) -> String) }
        fun main() { A.B(second = { it }, first = { it + 1 }) }
        """,
        """
        class A { class B {
            constructor(f: (String) -> String, marker: String)
            constructor(f: (Int) -> Int, marker: Int)
        } }
        fun main() { A.B({ it + 1 }, 7) }
        """,
        """
        class A { class B(val f: (String) -> String) }
        fun identity(s: String): String = s
        fun identity(i: Int): Int = i
        fun main() { A.B(::identity) }
        """,
    ])
    func acceptsContextualArguments(source: String) throws {
        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")
    }

    @Test(arguments: [
        "val value = A.B(listOf(\"a\"), { it })",
        "val value = A.B<String>(listOf(\"a\"), { it })",
        "val value: A.B<String> = A.B(listOf(\"a\"), { it })",
        "val value = A.B(f = { it }, xs = listOf(\"a\"))",
    ])
    func genericConstructorInfersString(statement: String) throws {
        let ctx = try semaContext(from: """
        class A { class B<T : Any>(val xs: List<T>, val f: (String) -> T) }
        fun main() { \(statement) }
        """, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(memberCallExprIDs(named: "B", in: ast, interner: ctx.interner).first {
            sema.bindings.callBinding(for: $0) != nil
        })
        let binding = try #require(sema.bindings.callBinding(for: call))
        let nestedClass = try #require(ctx.symbol("A.B"))
        #expect(sema.symbols.symbol(binding.chosenCallee)?.kind == .constructor)
        #expect(sema.symbols.parentSymbol(for: binding.chosenCallee) == nestedClass)
        #expect(sema.bindings.exprType(for: call) == sema.types.make(.classType(ClassType(
            classSymbol: nestedClass,
            args: [.invariant(sema.types.stringType)],
            nullability: .nonNull
        ))))
    }

    @Test(arguments: [
        """
        class A { class B(val f: (String) -> String) }
        fun main() { A.B({ s: Int -> s }) }
        """,
        """
        class A { class B(val f: (String) -> String) }
        fun main() { A.B({ 1 }) }
        """,
        """
        class A { class B(val f: (String) -> String) }
        fun main() { A.B({ it - 1 }) }
        """,
        """
        class A { class B(val f: (String) -> String) }
        fun main() { A.B({ x, y -> x }) }
        """,
        """
        class A { class B private constructor(val f: (String) -> String) }
        fun main() { A.B({ it }) }
        """,
        """
        class A { class B<T : Any>(val xs: List<T>, val f: (String) -> T) }
        fun main() { A.B<String>(listOf("a"), { 1 }) }
        """,
    ])
    func rejectsInvalidArguments(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "Invalid nested constructor argument must be rejected")
    }

    @Test
    func conflictingImplicitParameterTypesRemainAmbiguous() throws {
        let ctx = try semaContext(from: """
        class A { class B {
            constructor(f: (String) -> String)
            constructor(f: (Int) -> Int)
        } }
        fun main() { A.B({ it }) }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0003", atLeast: true)], includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0003" }, "Expected overload ambiguity: \(errors)")
    }
}

@Suite
struct QualifiedNestedObjectTests {
    @Test(arguments: ["class", "interface"])
    func resolvesNestedSingletonThroughPackage(ownerKind: String) throws {
        let context = try semaContext(
            from: """
        package sample
        \(ownerKind) Holder { object Nested { fun run() {} } }
        fun use() { sample.Holder.Nested.run() }
        """,
            includeStdlib: false
        )
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let nested = try #require(context.symbol("sample.Holder.Nested"))
        let accesses = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, _) = ast.arena.expr(id),
                  name == context.interner.intern("Nested") else { return nil }
            return id
        }
        #expect(accesses.count == 1)
        #expect(accesses.allSatisfy { sema.bindings.identifierSymbol(for: $0) == nested && sema.bindings.isFQNQualifiedValueExpr($0) })
    }

    @Test
    func anObjectShadowingTheRootPackageKeepsItsReceiver() throws {
        let sources = [
            "/tmp/qualified-nested-library.kt": "package library\ninterface Holder { object Nested { fun run() {} } }",
            "/tmp/qualified-nested-client.kt": """
            package client
            class Item { fun run() {} }
            class Container { val Nested = Item() }
            object library { val Holder = Container() }
            fun use() { library.Holder.Nested.run() }
            """,
        ]
        let options = CompilerOptions(moduleName: "Shadow", inputs: sources.keys.sorted(), outputPath: "/tmp/unused-qualified-nested",
                                      emit: .kirDump, target: defaultTargetTriple(), includeStdlib: false)
        let context = CompilerDriver().runFrontend(options: options, inMemorySources: sources.mapValues { Data($0.utf8) }).context
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let expected = try #require(context.symbol("client.Item.run"))
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, _) = ast.arena.expr(id),
                  name == context.interner.intern("run") else { return nil }
            return id
        }
        #expect(calls.count == 1)
        #expect(calls.allSatisfy { sema.bindings.callBinding(for: $0)?.chosenCallee == expected })
    }

    @Test
    func aGlobalValueShadowingThePackageKeepsItsReceiver() throws {
        let context = try semaContext(
            from: """
        package sample
        interface Holder { object Nested { fun run() {} } }
        class Item { fun run() {} }
        class Container { val Nested = Item() }
        class Receiver { val Holder = Container() }
        val sample = Receiver()
        fun use() { sample.Holder.Nested.run() }
        """,
            includeStdlib: false
        )
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let expected = try #require(context.symbol("sample.Item.run"))
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, _) = ast.arena.expr(id),
                  name == context.interner.intern("run") else { return nil }
            return id
        }
        #expect(calls.count == 1)
        #expect(calls.allSatisfy { sema.bindings.callBinding(for: $0)?.chosenCallee == expected })
    }

    @Test
    func privateIntermediateOwnerRemainsInaccessible() throws {
        try withTemporaryFile(contents: """
        package sample
        class Holder { private class Hidden { object Nested { fun run() {} } } }
        fun use() { sample.Holder.Hidden.Nested.run() }
        """) { path in
            let context = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(context)
            #expect(context.diagnostics.hasError)
        }
    }

    @Test
    func privateNestedSingletonRemainsInaccessible() throws {
        try withTemporaryFile(contents: """
        package sample
        interface Holder { private object Nested { fun run() {} } }
        fun use() { sample.Holder.Nested.run() }
        """) { path in
            let context = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(context)
            #expect(context.diagnostics.hasError)
        }
    }
}

@Suite
struct QualifiedNestedTypeArgumentValidationTests {
    @Test
    func importedAliasToInnerClassKeepsQualifierArguments() throws {
        let ctx = try semaContext(from: [
            """
            package model
            class Outer<T> { inner class Inner<U> }
            """,
            """
            package user
            import model.Outer as Renamed
            fun accept(value: Renamed<Int>.Inner<String>) {
                val cast = value as Renamed<Int>.Inner<String>
            }
            """,
        ], includeStdlib: false)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func importedAliasToStaticNestedClassRejectsQualifierArguments() throws {
        let ctx = try semaContext(
            from: [
                """
                package model
                class Outer<T> { class Nested<U> }
                """,
                """
                package user
                import model.Outer as Renamed
                fun accept(value: Renamed<Int>.Nested<String>) {}
                """,
            ],
            expecting: [
                .error(
                    "KSWIFTK-SEMA-0496",
                    containing: "Type arguments are not allowed for a non-inner nested class's qualifier"
                ),
            ],
            includeStdlib: false
        )

        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0496", severity: .error).count == 1)
    }

    @Test
    func qualifiedTypeArgumentsAreCheckedPerSegment() throws {
        let ctx = try semaContext(
            from: """
            class Outer<T> { inner class Inner<U> }
            fun accept(value: Outer<Int, String>.Inner) {}
            """,
            expecting: [
                .error("KSWIFTK-SEMA-0497", containing: "expected 1 but got 2"),
            ],
            includeStdlib: false
        )

        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0497", severity: .error).count == 1)
    }

    @Test
    func qualifierRejectionAndArityErrorsFollowSegmentOrder() throws {
        let ctx = try semaContext(
            from: """
            class Outer<T> {
                class Middle<A, B> { inner class Leaf<U> }
            }
            fun accept(value: Outer<Int, String>.Middle<Int, String, Boolean>.Leaf) {}
            """,
            expecting: [
                .error("KSWIFTK-SEMA-0496", containing: "non-inner nested class's qualifier"),
                .error("KSWIFTK-SEMA-0497", containing: "expected 2 but got 3"),
            ],
            includeStdlib: false
        )

        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0496", "KSWIFTK-SEMA-0497"])
    }
}
