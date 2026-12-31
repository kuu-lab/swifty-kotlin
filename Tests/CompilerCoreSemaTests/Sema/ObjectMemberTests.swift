@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ObjectMemberFunctionImportTests {
    @Test(arguments: [
        ("import views.Factories.freeze", "freeze"),
        ("import views.Factories.freeze as freeze", "freeze"),
        ("import views.Factories.freeze as frozenCopy", "frozenCopy"),
        ("import views.Factories", "Factories.freeze"),
        ("import views.Factories as Views", "Views.freeze"),
    ])
    func genericObjectMemberAcrossFiles(importAndCall: (String, String)) throws {
        let ctx = try semaContext(
            from: [
            """
            package views
            object Factories {
                fun <T> freeze(values: List<T>): List<T> = values
            }
            """,
            """
            \(importAndCall.0)
            fun frozen(values: List<String>): List<String> = \(importAndCall.1)(values)
            fun main() {}
            """,
        ],
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func sameFileObjectMemberImportsResolveAlongsideOverloads() throws {
        let ctx = try semaContext(
            from: [
            """
            package views

            import views.Factories.freeze
            import views.Factories.freeze as frozenCopy
            import views.Numbers.convert
            import views.Words.convert

            class Box<T>(val value: T)

            object Factories {
                fun <T> freeze(values: Box<T>): Box<T> = values
            }
            object Numbers {
                fun convert(value: Int): Int = value
                fun convert(value: Int, block: (Int) -> Int): Int = block(value)
            }
            object Words {
                fun convert(value: String): String = value
                fun convert(value: String, block: (String) -> String): String = block(value)
            }

            fun frozen(values: Box<String>): Box<String> = freeze(values)
            fun copied(values: Box<String>): Box<String> = frozenCopy(values)
            fun number(): Int = convert(3)
            fun word(): String = convert("ok")
            fun numberWithTransform(): Int = convert(3) { it + 1 }
            fun wordWithTransform(): String = convert("ok") { it + "!" }
            """,
        ],
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func importedOverloadsUseEachObjectReceiver() throws {
        let ctx = try semaContext(
            from: [
            """
            package views
            object Numbers { fun convert(value: Int): Int = value }
            object Words { fun convert(value: String): String = value }
            """,
            """
            import views.Numbers.convert
            import views.Words.convert
            fun number(): Int = convert(1)
            fun word(): String = convert("word")
            class Reader { fun read(): String = convert("reader") }
            fun Int.read(): String = convert("extension")
            """,
        ],
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func instanceMemberImportStillRequiresReceiver(aliased: Bool) throws {
        let ctx = try semaContext(
            from: [
            "package views\nclass Factory { fun freeze(value: Int): Int = value }",
            """
            import views.Factory.freeze\(aliased ? " as frozenCopy" : "")
            fun frozen(): Int = \(aliased ? "frozenCopy" : "freeze")(1)
            """,
        ],
            expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)],
            includeStdlib: false
        )
        let errors = diagnosticsForPath(ctx.inputPath(1), in: ctx).filter { $0.severity == .error }
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0002" }, "\(errors)")
    }

    @Test
    func importedOverloadsContextualizeImplicitLambdaParameters() throws {
        let ctx = try semaContext(
            from: [
            """
            package views
            object Numbers {
                fun convert(value: Int, block: (Int) -> Int): Int = block(value)
            }
            object Words {
                fun convert(value: String, block: (String) -> String): String = block(value)
            }
            """,
            """
            import views.Numbers.convert
            import views.Words.convert
            fun number(): Int = convert(1) { it + 1 }
            fun word(): String = convert("word") { it + "!" }
            class Reader { fun read(): Int = convert(2) { it + 2 } }
            """,
        ],
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func equallyApplicableImportsRemainAmbiguous() throws {
        let ctx = try semaContext(
            from: [
            """
            package views
            object First { fun freeze(value: Int): Int = value }
            object Second { fun freeze(value: Int): Int = value }
            """,
            """
            import views.First.freeze
            import views.Second.freeze
            fun frozen(): Int = freeze(1)
            """,
        ],
            expecting: [.anySeverity("KSWIFTK-SEMA-0003", atLeast: true)],
            includeStdlib: false
        )
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0003" },
                "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func objectMemberExtensionImportStillRequiresExtensionReceiver() throws {
        let ctx = try semaContext(
            from: [
            "package views\nobject Factory { fun Int.freeze(): Int = this }",
            """
            import views.Factory.freeze as frozenCopy
            fun frozen(): Int = frozenCopy()
            """,
        ],
            expecting: [.error(atLeast: true)],
            includeStdlib: false
        )
        #expect(ctx.diagnostics.hasError, "Expected a missing extension receiver diagnostic")
    }

    @Test(arguments: [false, true])
    func nullableExplicitObjectReceiverStillRequiresSafeCall(safe: Bool) throws {
        try withTemporaryFiles(contents: ["""
            object Factory { fun value(): Int = 1 }
            fun read(factory: Factory?): Int\(safe ? "?" : "") = factory\(safe ? "?." : ".")value()
            """]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(ctx)
            #expect(ctx.diagnostics.hasError == !safe, "\(ctx.diagnostics.diagnostics)")
        }
    }

    @Test
    func bareImportDoesNotCacheSuccessForNullableExplicitReceiver() throws {
        let ctx = try semaContext(
            from: [
            "package views\nobject Factory { fun value(): Int = 1 }",
            """
            import views.Factory
            import views.Factory.value
            fun Factory?.read(): Int {
                value()
                return this.value()
            }
            """,
        ],
            expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)],
            includeStdlib: false
        )
        let errors = diagnosticsForPath(ctx.inputPath(1), in: ctx).filter { $0.severity == .error }
        #expect(errors.count == 1, "\(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0002", "\(errors)")
    }

    @Test
    func nullableImplicitObjectReceiverWithoutImportIsRejected() throws {
        let ctx = try semaContext(
            from: ["""
            object Factory { fun value(): Int = 1 }
            fun Factory?.read(): Int = value()
            """],
            expecting: [.error(atLeast: true)],
            includeStdlib: false
        )
        #expect(ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func smartCastImplicitObjectReceiverWithoutImportStillWorks() throws {
        let ctx = try semaContext(
            from: ["""
            object Factory { fun value(): Int = 1 }
            fun Factory?.read(): Int {
                if (this == null) return 0
                return value()
            }
            """],
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct ObjectQualifiedNestedConstructorTests {
    private func context(_ source: String) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    @Test(arguments: [
        "object Holder { class Child }; fun result() = Holder.Child()",
        "class Holder { class Child }; fun result() = Holder.Child()",
        "object Holder { class Child(val n: Int) }; fun result() = Holder.Child(7)",
        "object Holder { class Child(val n: Int = 7) }; fun result() = Holder.Child()",
        "object Outer { object Holder { class Child } }; fun result() = Outer.Holder.Child()",
        "import Holder as Alias; object Holder { class Child }; fun result() = Alias.Child()",
    ])
    func qualifierSelectsNestedConstructor(source: String) throws {
        let ctx = context(source)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(memberCallExprIDs(named: "Child", in: ast, interner: ctx.interner).first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(sema.symbols.symbol(binding.chosenCallee)?.kind == .constructor)
        #expect(sema.bindings.isTypeQualifiedConstructorCallExpr(call))
        let owner = try #require(sema.symbols.parentSymbol(for: binding.chosenCallee))
        #expect(sema.bindings.exprType(for: call) == sema.types.make(.classType(ClassType(
            classSymbol: owner, args: [], nullability: .nonNull
        ))))
    }

    @Test func ordinaryObjectMemberKeepsInstanceReceiver() throws {
        let ctx = context("""
        object Holder { val n: Int = 7; fun child(): Int = n; class Child }
        fun result(): Int = Holder.child()
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(memberCallExprIDs(named: "child", in: ast, interner: ctx.interner).first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(sema.symbols.symbol(binding.chosenCallee)?.kind == .function)
        #expect(!sema.bindings.isTypeQualifiedConstructorCallExpr(call))
    }

    @Test(arguments: [
        "class Child(val n: String); fun Child(n: Int): Int = 42",
        "class Child private constructor(val n: Number); fun Child(n: Int): Int = 42",
    ])
    func inapplicableConstructorYieldsToObjectFactory(members: String) throws {
        let ctx = context("object Holder { \(members) }; fun result(): Int = Holder.Child(7)")
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(memberCallExprIDs(named: "Child", in: ast, interner: ctx.interner).first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(sema.symbols.symbol(binding.chosenCallee)?.kind == .function)
        #expect(sema.bindings.exprType(for: call) == sema.types.intType)
        #expect(!sema.bindings.isTypeQualifiedConstructorCallExpr(call))
    }

    @Test(arguments: [
        ("object Holder { private class Child }; fun result() = Holder.Child()", "KSWIFTK-SEMA-0040"),
        ("object Holder { class Child private constructor() }; fun result() = Holder.Child()", "KSWIFTK-SEMA-0040"),
        ("object Holder { class Child(val n: Int) }; fun result() = Holder.Child(\"bad\")", "KSWIFTK-SEMA-0473"),
        ("object Holder { class Child(val n: Int) }; fun result() = Holder.Child()", "KSWIFTK-SEMA-0480"),
        ("object Holder { class Child }; fun result() { val holder = Holder; holder.Child() }", "KSWIFTK-SEMA-0024"),
        ("object Holder { class Child }; fun result() = Holder?.Child()", "KSWIFTK-SEMA-0024"),
        ("object Holder { class Child; fun result() = this.Child() }", "KSWIFTK-SEMA-0024"),
        ("class Holder { class Child }; fun result() = Holder().Child()", "KSWIFTK-SEMA-0024"),
    ])
    func invalidCallsRemainRejected(source: String, diagnostic: String) throws {
        let ctx = context(source)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.severity == .error && $0.code == diagnostic },
                "\(ctx.diagnostics.diagnostics)")
        if diagnostic == "KSWIFTK-SEMA-0480" {
            let errors = ctx.errorDiagnostics
            #expect(errors.count == 1)
            let missing = try #require(errors.first)
            #expect(missing.code == diagnostic)
            #expect(missing.message == "No value passed for parameter 'n'.")
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let calls = memberCallExprIDs(named: "Child", in: ast, interner: ctx.interner)
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            #expect(missing.primaryRange == ast.arena.exprRange(call))
            #expect(sema.bindings.callBinding(for: call) == nil)
        }
    }
}

@Suite
struct ObjectMemberImportTests {
    private let owner = """
    package sample
    object Owner { fun compare(a: Any?, b: Any?): Boolean = a === b }
    """

    @Test(arguments: [
        ("import sample.Owner.compare as compareValues", "compareValues"),
        ("import sample.Owner.compare", "compare"),
        ("import sample.Owner", "Owner.compare"),
    ])
    func explicitObjectMemberCallsResolve(importAndName: (String, String)) throws {
        let usage = """
        \(importAndName.0)
        fun same(a: Any?, b: Any?): Boolean = \(importAndName.1)(a, b)
        fun main() {}
        """
        let ctx = try kirContext(from: [owner, usage], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func privateObjectMembersRemainInaccessible(aliased: Bool) throws {
        let declaration = owner.replacingOccurrences(of: "fun compare", with: "private fun compare")
        let usage = """
        import sample.Owner.compare\(aliased ? " as compareValues" : "")
        fun same(a: Any?, b: Any?): Boolean = \(aliased ? "compareValues" : "compare")(a, b)
        """
        let ctx = try semaContext(from: [declaration, usage], expecting: [.anySeverity("KSWIFTK-SEMA-0040", atLeast: true)], includeStdlib: false)
        assertHasDiagnostic("KSWIFTK-SEMA-0040", in: diagnosticsForPath(ctx.inputPath(1), in: ctx))
    }

    @Test
    func objectWildcardImportRemainsRejected() throws {
        let usage = """
        import sample.Owner.*
        fun same(a: Any?, b: Any?): Boolean = compare(a, b)
        """
        let ctx = try semaContext(from: [owner, usage], expecting: [.anySeverity("KSWIFTK-SEMA-0027", atLeast: true)], includeStdlib: false)
        assertHasDiagnostic("KSWIFTK-SEMA-0027", in: diagnosticsForPath(ctx.inputPath(1), in: ctx))
    }

    @Test
    func importedMemberExtensionStillRequiresExtensionReceiver() throws {
        let declaration = """
        package sample
        object Owner { fun Owner.value(): Int = 42 }
        """
        let usage = """
        import sample.Owner.value as importedValue
        fun read(): Int = importedValue()
        """
        let ctx = try semaContext(from: [declaration, usage], expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], includeStdlib: false)
        assertHasDiagnostic("KSWIFTK-SEMA-0002", in: diagnosticsForPath(ctx.inputPath(1), in: ctx))
    }
}
