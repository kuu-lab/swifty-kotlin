@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct NestedTypeAliasResolutionTests {
    private func context(_ sources: [String], includeStdlib: Bool = false) throws -> CompilationContext {
        let paths = sources.indices.map { "/nested-typealias/input\($0).kt" }
        let ctx = makeCompilationContext(inputs: paths, includeStdlib: includeStdlib)
        for (path, source) in zip(paths, sources) {
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        }
        try runSema(ctx)
        return ctx
    }

    private func expectAlias(
        _ aliasPath: [String], target targetPath: [String],
        in ctx: CompilationContext, nullability: Nullability = .nonNull
    ) throws -> ClassType {
        let sema = try #require(ctx.sema)
        let alias = try #require(sema.symbols.lookup(fqName: aliasPath.map(ctx.interner.intern)))
        let underlying = try #require(sema.symbols.typeAliasUnderlyingType(for: alias))
        guard case let .classType(classType) = sema.types.kind(of: underlying) else {
            Issue.record("Expected nominal alias, got \(sema.types.kind(of: underlying))")
            throw CompilerPipelineError.invalidInput("Expected nominal alias")
        }
        #expect(sema.symbols.symbol(classType.classSymbol)?.fqName == targetPath.map(ctx.interner.intern))
        #expect(classType.nullability == nullability)
        #expect(sema.symbols.lookupAll(fqName: targetPath.map(ctx.interner.intern)).count == 1)
        return classType
    }

    @Test(arguments: [true, false])
    func aliasAndConstructorResolveRegardlessOfDeclarationOrder(aliasFirst: Bool) throws {
        let owner = "class Outer { class Nested { fun f(): String = \"n\" } }"
        let alias = "typealias Alias = Outer.Nested"
        let source = (aliasFirst ? [alias, owner] : [owner, alias]).joined(separator: "\n")
            + "\nfun result(): String = Alias().f()"
        let ctx = try context([source])
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        _ = try expectAlias(["Alias"], target: ["Outer", "Nested"], in: ctx)
    }

    @Test
    func genericNestedTypeAliasResolvesBeforeTypeParameterRegistration() throws {
        let ctx = try semaContext(from: """
        class Outer { class Nested<T> }
        typealias Box = Outer.Nested<String>
        """, includeStdlib: false)
        let alias = try expectAlias(["Box"], target: ["Outer", "Nested"], in: ctx)
        #expect(alias.args.count == 1)
    }

    @Test(arguments: [true, false])
    func importedNestedTypesResolveAcrossFiles(ownerFirst: Bool) throws {
        let owner = """
        package model
        class Outer { class Middle { class Nested<T>(val value: T) } }
        """
        let user = """
        package user
        import model.Outer as Renamed
        typealias Alias<T> = Renamed.Middle.Nested<T>
        typealias Nullable = model.Outer.Middle.Nested<String>?
        fun make(): Alias<String> = Alias("n")
        fun nullable(x: Nullable): Nullable = x
        """
        let ctx = try context(ownerFirst ? [owner, user] : [user, owner])
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let generic = try expectAlias(["user", "Alias"], target: ["model", "Outer", "Middle", "Nested"], in: ctx)
        #expect(generic.args.count == 1)
        _ = try expectAlias(["user", "Nullable"], target: ["model", "Outer", "Middle", "Nested"], in: ctx, nullability: .nullable)
    }

    @Test(arguments: ["import model.Outer", "import model.*", ""])
    func packageAndImportQualificationResolve(importLine: String) throws {
        let owner = "package model; class Outer { class Nested }"
        let package = importLine.isEmpty ? "model" : "user"
        let ctx = try context([
            "package \(package)\n\(importLine)\ntypealias Alias = Outer.Nested\nfun make(): Alias = Alias()",
            owner,
        ])
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        _ = try expectAlias([package, "Alias"], target: ["model", "Outer", "Nested"], in: ctx)
    }

    @Test func interfaceObjectEnumAndCompanionOwnersResolve() throws {
        let ctx = try context(["""
        typealias InInterface = Holder.Nested
        typealias InObject = Singleton.Nested
        typealias NestedObject = Singleton.Item
        typealias InEnum = Choice.Nested
        typealias InCompanion = Outer.Companion.Nested
        typealias InNamedCompanion = Named.Factory.Nested
        interface Holder { class Nested }
        object Singleton { class Nested; object Item }
        enum class Choice { ONLY; class Nested }
        class Outer { companion object { class Nested } }
        class Named { companion object Factory { class Nested } }
        """], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        for (alias, target) in [
            ("InInterface", ["Holder", "Nested"]),
            ("InObject", ["Singleton", "Nested"]),
            ("NestedObject", ["Singleton", "Item"]),
            ("InEnum", ["Choice", "Nested"]),
            ("InCompanion", ["Outer", "Companion", "Nested"]),
            ("InNamedCompanion", ["Named", "Factory", "Nested"]),
        ] {
            _ = try expectAlias([alias], target: target, in: ctx)
        }
    }

    @Test func missingQualifierDoesNotBindSameShortName() throws {
        let ctx = try context(["""
        class Other { class Nested }
        class Outer
        typealias Alias = Outer.Nested
        """])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0025" })
    }

    @Test func duplicateNestedDeclarationsRemainErrors() throws {
        let ctx = try context(["class Outer { class Nested; class Nested }"])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0001" })
    }

    @Test func nestedConstructorsDoNotLeakIntoFileScope() throws {
        let ctx = try context(["""
        class Outer { class Nested }
        fun wrong() = Nested()
        """])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0023" })
    }

    // MARK: - Member-declared and function-local typealiases (KUU-3840)

    @Test func memberTypeAliasResolvesInClassBody() throws {
        let ctx = try context(["""
        class Local2<T>(val p: T)
        open class Local {
            typealias LocalTAtoLocal = Local
            typealias LocalTAtoLocal2<K> = Local2<K>
            fun test() = LocalTAtoLocal2("OK").p
        }
        fun main() = Local().test()
        """])
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        _ = try expectAlias(["Local", "LocalTAtoLocal"], target: ["Local"], in: ctx)
        let generic = try expectAlias(["Local", "LocalTAtoLocal2"], target: ["Local2"], in: ctx)
        #expect(generic.args.count == 1)
    }

    @Test func memberTypeAliasSupportsQualifiedConstructorAndTypePositions() throws {
        let ctx = try context(["""
        class Local2<T>(val p: T)
        open class Local {
            typealias LocalTAtoLocal = Local
            typealias LocalTAtoLocal2<K> = Local2<K>
        }
        val x: Local.LocalTAtoLocal = Local.LocalTAtoLocal()
        val y: Local.LocalTAtoLocal2<Int> = Local.LocalTAtoLocal2(1)
        """])
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        _ = try expectAlias(["Local", "LocalTAtoLocal2"], target: ["Local2"], in: ctx)
    }

    @Test func functionLocalTypeAliasResolvesInBody() throws {
        let ctx = try context(["""
        open class Local { fun test() = "OK" }
        fun main() {
            typealias TAtoLocal = Local
            println(TAtoLocal().test())
        }
        """], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func typeAliasInsideLocalClassResolvesThroughMemberScope() throws {
        let ctx = try context(["""
        fun f(): String {
            class Local2<T>(val p: T)
            open class Local {
                typealias LocalTAtoLocal = Local
                typealias LocalTAtoLocal2<K> = Local2<K>
                fun test() = LocalTAtoLocal2("OK").p
            }
            typealias TAtoLocal = Local
            val qualified: Local.LocalTAtoLocal = Local.LocalTAtoLocal()
            return Local().test() + qualified.test() + TAtoLocal().test()
        }
        """], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func localTypeAliasToInnerClassConstructsWithReceiver() throws {
        let ctx = try context(["""
        open class Generic<K>(val k: K) {
            inner class Inner<K2>(val k2: K2)
        }
        fun f(): String {
            typealias TAtoInner<K, L> = Generic<K>.Inner<L>
            val genericObj = Generic<Int>(42)
            return genericObj.TAtoInner<Int, String>("OK").k2
        }
        """], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func qualifiedInnerAliasStillRequiresContainingReceiver() throws {
        let ctx = try context(["""
        class Outer {
            inner class Inner(val x: Int)
            typealias TAtoInner = Inner
        }
        fun bad() = Outer.TAtoInner(1)
        """])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0437" })
    }

    @Test func localTypeAliasCallableReferenceResolves() throws {
        let ctx = try context(["""
        open class Local { fun test() = "OK" }
        fun f(): String {
            typealias TAtoLocal = Local
            val callable = ::TAtoLocal
            return callable().test()
        }
        """], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    // MARK: - Member typealias to sibling nested type (KUU-3769)

    @Test func memberTypeAliasResolvesSiblingNestedEnum() throws {
        // kotlinx-cli ArgParser.kt:215 pattern: `typealias T = E` where E is
        // an enum nested in the same class. Member access through the alias
        // (T.X) must resolve too.
        let ctx = try context(["""
        class A {
            enum class E { X, Y }
            typealias T = E
            fun f(): T = T.X
        }
        fun main() = A().f()
        """])
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        _ = try expectAlias(["A", "T"], target: ["A", "E"], in: ctx)
    }

    @Test func memberTypeAliasResolvesSiblingDeclaredLater() throws {
        let ctx = try context(["""
        class A {
            typealias T = E
            enum class E { X, Y }
            fun f(): T = T.X
        }
        fun main() = A().f()
        """])
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        _ = try expectAlias(["A", "T"], target: ["A", "E"], in: ctx)
    }

    @Test func memberTypeAliasResolvesSiblingNestedClass() throws {
        let ctx = try context(["""
        class B {
            class N(val v: Int)
            typealias Alias = N
            fun make(): Alias = Alias(7)
        }
        fun main() = B().make().v
        """])
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        _ = try expectAlias(["B", "Alias"], target: ["B", "N"], in: ctx)
    }

    // MARK: - Owner-qualified alias access (KUU-4010)

    @Test func memberTypeAliasQualifiedAccessFromOutsideClass() throws {
        // KUU-4010 minimal repro: the alias also serves as a parameter type,
        // `C.T` works in type position, and the enum entry stays reachable
        // through the owner-qualified alias path (`C.T.X`) from outside the
        // class. Fixed by KUU-3840; pinned here as regression coverage.
        let ctx = try context(["""
        class C {
            enum class E { X, Y }
            typealias T = E
            fun f(t: T) = t
        }
        fun check(): C.T {
            C().f(C.T.X)
            return C.T.Y
        }
        """])
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        _ = try expectAlias(["C", "T"], target: ["C", "E"], in: ctx)
    }

    @Test func annotatedMemberTypeAliasResolvesSiblingNestedEnum() throws {
        // KUU-3926: the kotlinx-cli ArgParser.kt:218 shape — a member
        // typealias carrying @Deprecated/@Suppress annotations whose RHS is
        // a sibling nested enum that the primary constructor signature also
        // references. The deprecated shim stays reachable through the
        // owner-qualified alias (`ArgParser.OPTION_PREFIX_STYLE.GNU`) from
        // outside the class.
        let ctx = try context(["""
        open class ArgParser(
            val programName: String,
            var prefixStyle: OptionPrefixStyle = OptionPrefixStyle.LINUX
        ) {
            enum class OptionPrefixStyle { LINUX, JVM, GNU }

            @Deprecated(
                "OPTION_PREFIX_STYLE is deprecated. Please, use OptionPrefixStyle.",
                ReplaceWith("OptionPrefixStyle", "kotlinx.cli.OptionPrefixStyle")
            )
            @Suppress("TOPLEVEL_TYPEALIASES_ONLY")
            typealias OPTION_PREFIX_STYLE = OptionPrefixStyle

            fun describe(): String = "$programName:$prefixStyle"
        }
        fun check(): ArgParser.OPTION_PREFIX_STYLE = ArgParser.OPTION_PREFIX_STYLE.GNU
        """])
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        _ = try expectAlias(
            ["ArgParser", "OPTION_PREFIX_STYLE"],
            target: ["ArgParser", "OptionPrefixStyle"],
            in: ctx
        )
    }
}

@Suite
struct TypeAliasQualifierMemberAccessTests {
    private func context(_ sources: [String], includeStdlib: Bool = false) throws -> CompilationContext {
        let paths = sources.indices.map { "/typealias-qualifier/input\($0).kt" }
        let ctx = makeCompilationContext(inputs: paths, includeStdlib: includeStdlib)
        for (path, source) in zip(paths, sources) {
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        }
        try runSema(ctx)
        return ctx
    }

    @Test func nestedClassConstructorThroughAliasIsRejected() throws {
        let ctx = try context(["""
        class Outer2 { class Nested }
        typealias A2 = Outer2
        fun main() { A2.Nested() }
        """])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test func bareNestedClassReferenceThroughAliasIsRejected() throws {
        let ctx = try context(["""
        class Outer2 { class Nested }
        typealias A2 = Outer2
        fun main() { val x = A2.Nested }
        """])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test func innerClassConstructorThroughAliasIsRejected() throws {
        let ctx = try context(["""
        class Outer { inner class I }
        typealias A = Outer
        fun main() { A.I() }
        """])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test func nestedObjectThroughAliasIsRejected() throws {
        let ctx = try context(["""
        class Outer2 { object Inner }
        typealias A2 = Outer2
        fun main() { A2.Inner }
        """])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test func companionObjectThroughAliasIsRejected() throws {
        let ctx = try context(["""
        class Outer2 { companion object { const val X = 1 } }
        typealias A2 = Outer2
        fun main() { val a = A2.Companion; val b = A2.Companion.X }
        """])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test func namedCompanionThroughAliasIsRejected() throws {
        let ctx = try context(["""
        class Outer3 { companion object Named { fun go() = 1 } }
        typealias A3 = Outer3
        fun main() { A3.Named.go() }
        """])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test func chainedAliasQualifierIsRejected() throws {
        let ctx = try context(["""
        class Outer2 { class Nested }
        typealias A2 = Outer2
        typealias B = A2
        fun main() { B.Nested() }
        """])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test func aliasQualifiedTypeReferenceIsRejected() throws {
        let ctx = try context(["""
        class Outer2 { class Nested }
        typealias A2 = Outer2
        fun main() { val x: A2.Nested? = null }
        """])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0025" })
    }

    @Test func aliasQualifiedIsCheckIsRejected() throws {
        let ctx = try context(["""
        class Outer2 { class Nested }
        typealias A2 = Outer2
        fun main() { val x: Any = Outer2.Nested(); val b = x is A2.Nested }
        """])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0025" })
    }

    @Test func companionFunctionThroughAliasResolves() throws {
        let ctx = try context(["""
        class Outer2 { companion object { fun make() = 1 } }
        typealias A2 = Outer2
        fun main() { A2.make() }
        """])
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func companionPropertyThroughAliasResolves() throws {
        let ctx = try context(["""
        class Outer2 { companion object { const val X = 1 } }
        typealias A2 = Outer2
        fun main() { A2.X }
        """])
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func enumEntryThroughAliasResolves() throws {
        let ctx = try context(["""
        enum class E { A, B }
        typealias EA = E
        fun main() { EA.A }
        """])
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func directAliasConstructorResolves() throws {
        let ctx = try context(["""
        class Outer2(val x: Int = 1)
        typealias A2 = Outer2
        fun main() { A2() }
        """])
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func aliasToNestedClassConstructorResolves() throws {
        let ctx = try context(["""
        class Outer2 { class Nested }
        typealias N = Outer2.Nested
        fun main() { N() }
        """])
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func genuineClassNameNestedAccessStillResolves() throws {
        let ctx = try context(["""
        class Outer2 { class Nested; object Inner }
        fun main() { Outer2.Nested(); Outer2.Inner }
        """])
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func importAliasQualifierStillResolvesNestedAccess() throws {
        let ctx = try context([
            """
            package other
            class Outer2 { class Nested }
            """,
            """
            import other.Outer2 as A2
            fun main() { A2.Nested() }
            """,
        ])
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func instanceMemberThroughAliasStaysRejected() throws {
        let ctx = try context(["""
        class Outer2 { fun foo() = 1 }
        typealias A2 = Outer2
        fun main() { A2.foo() }
        """])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }
}
