@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

/// Kotlin exposes an inherited nested classifier by simple name only through
/// the superclass chain: a classifier nested in an interface supertype is
/// unresolved when named bare inside a subtype, and remains so even when the
/// interface is reached transitively through a superclass. Qualified
/// references (`Contract.Entry`) stay valid because they name the declaring
/// classifier's member directly (KUU-3637, KUU-3636).
@Suite
struct InheritedInterfaceNestedClassifierTests {
    private func context(_ source: String, library: Bool) throws -> CompilationContext {
        if library { TestStdlibCache.shared.prepare() }
        let artifact = library ? try #require(CompilerOptions.defaultStdlibLibraryPath) : nil
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [path], includeStdlib: false,
            stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: false
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    private func expectReject(_ source: String, codes: Set<String>) throws {
        let ctx = try context(source, library: false)
        try runSema(ctx)
        let emitted = Set(ctx.errorDiagnostics.map(\.code))
        #expect(
            !emitted.isDisjoint(with: codes),
            "expected one of \(codes), got \(ctx.diagnostics.diagnostics)"
        )
    }

    // MARK: - SAM construction (KUU-3637)

    @Test
    func interfaceInheritedSamConstructorIsUnresolved() throws {
        try expectReject("""
        interface Contract { fun interface Entry { fun get(): String } }
        class Child : Contract { fun value(): Contract.Entry = Entry { "sam" } }
        """, codes: ["KSWIFTK-SEMA-0023"])
    }

    @Test
    func classInheritedSamConstructorResolves() throws {
        let ctx = try context("""
        open class Base { fun interface Entry { fun get(): String } }
        class Child : Base() { fun value(): Base.Entry = Entry { "sam" } }
        """, library: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected: \(ctx.diagnostics.diagnostics)")
    }

    // MARK: - Companion invoke through a nested interface (KUU-3636)

    @Test
    func interfaceInheritedCompanionInvokeIsUnresolved() throws {
        try expectReject("""
        interface Contract {
            interface Entry {
                companion object { operator fun invoke(text: String): String = "invoke:" + text }
            }
        }
        class Child : Contract { fun value(): String = Entry("inner") }
        """, codes: ["KSWIFTK-SEMA-0023"])
    }

    @Test
    func classInheritedCompanionInvokeResolves() throws {
        let ctx = try context("""
        open class Base {
            interface Entry {
                companion object { operator fun invoke(text: String): String = "invoke:" + text }
            }
        }
        class Child : Base() { fun value(): String = Entry("inner") }
        """, library: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected: \(ctx.diagnostics.diagnostics)")
    }

    // MARK: - Ordinary nested-class constructors

    @Test
    func interfaceInheritedNestedConstructorIsUnresolved() throws {
        try expectReject("""
        interface Contract { class Entry { fun get(): String = "x" } }
        class Child : Contract { fun value(): Contract.Entry = Entry() }
        """, codes: ["KSWIFTK-SEMA-0023"])
    }

    @Test
    func classInheritedNestedConstructorResolves() throws {
        let ctx = try context("""
        open class Base { class Entry { fun get(): String = "x" } }
        class Child : Base() { fun value(): Base.Entry = Entry() }
        """, library: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func deepClassChainInheritsNestedConstructor() throws {
        let ctx = try context("""
        open class GrandBase { class Entry { fun get(): String = "deep" } }
        open class Base : GrandBase()
        class Child : Base() { fun value(): GrandBase.Entry = Entry() }
        """, library: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected: \(ctx.diagnostics.diagnostics)")
    }

    // MARK: - Type-position references

    @Test
    func interfaceInheritedNestedTypeIsUnresolved() throws {
        try expectReject("""
        interface Contract { class Entry }
        class Child : Contract { fun value(): Entry? = null }
        """, codes: ["KSWIFTK-SEMA-0025"])
    }

    @Test
    func classInheritedNestedTypeResolves() throws {
        let ctx = try context("""
        open class Base { class Entry }
        class Child : Base() { fun value(): Entry? = null }
        """, library: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func transitiveInterfaceThroughClassIsUnresolved() throws {
        // `Base : Contract` pulls Contract's members into Base's member scope
        // for calls and properties, but not its nested classifiers.
        try expectReject("""
        interface Contract { class Entry }
        open class Base : Contract
        class Child : Base() { fun value(): Contract.Entry? = null as Entry? }
        """, codes: ["KSWIFTK-SEMA-0025"])
    }

    @Test
    func interfaceToInterfaceNestedTypeIsUnresolved() throws {
        try expectReject("""
        interface Outer { class Entry }
        interface Inner : Outer
        class Child : Inner { fun value(): Inner.Entry? = null as Entry? }
        """, codes: ["KSWIFTK-SEMA-0025"])
    }

    // MARK: - Value / reference positions

    @Test
    func interfaceInheritedNestedObjectIsUnresolved() throws {
        try expectReject("""
        interface Contract { object Entry }
        class Child : Contract { fun value(): Contract.Entry = Entry }
        """, codes: ["KSWIFTK-SEMA-0022"])
    }

    @Test
    func interfaceInheritedClassLiteralIsUnresolved() throws {
        try expectReject("""
        interface Contract { class Entry }
        class Child : Contract { fun value() = Entry::class }
        """, codes: ["KSWIFTK-SEMA-0022"])
    }

    @Test
    func unrelatedNestedClassifierIsUnresolvedByBareName() throws {
        try expectReject("""
        class Other { class Entry }
        class Unrelated { fun value(): Other.Entry? = null as Entry? }
        """, codes: ["KSWIFTK-SEMA-0025"])
    }

    // MARK: - Lexical visibility is preserved

    @Test
    func lexicalNestedClassifierResolves() throws {
        let ctx = try context("""
        class Outer {
            class Entry { fun get(): String = "ok" }
            fun value(): Entry = Entry()
        }
        """, library: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func qualifiedInterfaceNestedTypeResolves() throws {
        let ctx = try context("""
        interface Contract { class Entry }
        class Child : Contract { fun value(): Contract.Entry? = null }
        """, library: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected: \(ctx.diagnostics.diagnostics)")
    }

    /// An explicitly imported nested classifier stays resolvable by simple
    /// name in type-parameter bounds: `import test.Ctx.Element` exposes
    /// `Element` to `Base<B : Element, E : B>` even though the global
    /// short-name fallback no longer re-binds nested classifiers. Header
    /// bound resolution must therefore honor the file's imports (this is
    /// what bundled `CoroutineContextImpl.AbstractCoroutineContextKey`
    /// relies on).
    @Test
    func explicitlyImportedNestedClassifierResolvesInBounds() throws {
        let ctx = try context("""
        package test
        import test.Ctx.Element
        interface Ctx { interface Element : Ctx }
        abstract class Base<B : Element, E : B>(private val f: (Element) -> E?)
        """, library: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct InheritedInterfaceQualifierTests {
    private func context(_ source: String) -> CompilationContext {
        let path = "/virtual/inherited-interface-qualifier.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    @Test(arguments: [false, true])
    func outerObjectWinsOverInheritedInterfaceClassifier(hasCompanion: Bool) throws {
        let companion = hasCompanion ? "companion object { val Key: Int = 7 }" : ""
        let ctx = context("""
        interface Root { interface Element : Root { \(companion) } }
        open class Base : Root.Element
        object Element { val Key: Int = 42 }
        class Child : Base() { fun lookup(): Int = Element.Key }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let name = ctx.interner.intern("Element")
        let qualifier = try #require(firstExprID(in: ast) { _, expr in
            if case let .nameRef(candidate, _) = expr { return candidate == name }
            return false
        })
        let object = try #require(sema.symbols.lookup(fqName: [name]))
        #expect(sema.bindings.identifierSymbol(for: qualifier) == object)
    }

    @Test
    func inheritedClassAndLexicalClassifiersRemainVisible() throws {
        let ctx = context("""
        open class Base { class Nested { companion object { val Key: Int = 13 } } }
        class Child : Base() { fun lookup(): Int = Nested.Key }
        interface Lexical {
            interface Local { companion object { val Key: Int = 17 } }
            fun lookup(): Int = Local.Key
        }
        fun qualified(): Int = Lexical.Local.Key
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func objectAliasAndLocalValueRemainVisible() throws {
        let ctx = context("""
        interface Root { interface Element : Root }
        open class Base : Root.Element
        object Element { val Key: Int = 42 }
        typealias Alias = Element
        class Holder(val Key: Int)
        class Child : Base() {
            fun alias(): Int = Alias.Key
            fun local(): Int { val Element = Holder(99); return Element.Key }
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func bareValueAndSafeCallUseTheOuterObject() throws {
        let ctx = context("""
        interface Root { interface Element : Root }
        open class Base : Root.Element
        object Element { val Key: Int = 42 }
        class Child : Base() {
            fun bare(): Any = Element
            fun safe(): Int = Element?.Key ?: 0
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let name = ctx.interner.intern("Element")
        let object = try #require(sema.symbols.lookup(fqName: [name]))
        let references = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .nameRef(candidate, _) = ast.arena.expr(id), candidate == name else { return nil }
            return id
        }
        #expect(references.count == 2)
        #expect(references.allSatisfy { sema.bindings.identifierSymbol(for: $0) == object })
    }

    @Test
    func normalObjectCompanionAndInheritedClassConstructorRemainUsable() throws {
        let ctx = context("""
        interface Root { interface Factory : Root; interface Normal }
        open class Base : Root.Factory { class Nested { val value = 13 } }
        object Normal { val value = 8 }
        class Factory { companion object { val value = 9 } }
        class Callable { companion object { operator fun invoke(arg: Int): Int = arg } }
        class Child : Base() {
            fun companionValue(): Boolean = Factory === Factory.Companion
            fun companionMember(): Int = Factory.value
            fun companionInvoke(): Int = Callable(5)
            fun nestedConstructor(): Int = Nested().value
            fun objectValue(): Boolean = Normal === Normal
            fun objectMember(): Int = Normal.value
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func explicitlyImportedInterfaceClassifierRemainsVisible() throws {
        let ctx = context("""
        import Root.Element
        interface Root { interface Element { companion object { val Key: Int = 23 } } }
        interface Other { interface Element }
        class Child : Other { fun lookup(): Int = Element.Key }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let name = ctx.interner.intern("Element")
        let qualifier = try #require(firstExprID(in: ast) { _, expr in
            if case let .nameRef(candidate, _) = expr { return candidate == name }
            return false
        })
        let imported = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Root"), name]))
        #expect(sema.bindings.identifierSymbol(for: qualifier) == imported)
    }

    @Test
    func missingOuterQualifierRemainsUnresolved() throws {
        let ctx = context("""
        interface Root { interface Element : Root { companion object { val Key: Int = 7 } } }
        open class Base : Root.Element
        class Child : Base() { fun lookup(): Int = Element.Key }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "An inherited interface classifier is not a qualifier")
    }

    @Test
    func typeAliasDoesNotExposeNestedClassifier() throws {
        let ctx = context("""
        interface Root { interface Element }
        typealias Alias = Root
        class Item : Alias.Element
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "A typealias cannot qualify a nested classifier")
    }

    @Test
    func inheritedClassifierDoesNotHideAliasNestedAccessRejection() throws {
        let ctx = context("""
        interface Root { interface Alias : Root }
        open class Base : Root.Alias
        class Outer { class Nested { companion object { val Key = 23 } }; companion object }
        typealias Alias = Outer
        class Child : Base() { fun invalid(): Int = Alias.Nested.Key }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "An alias still cannot qualify a nested classifier")
    }

    @Test
    func aliasCompanionMemberRemainsVisibleDespiteInheritedName() throws {
        let ctx = context("""
        interface Root { interface Alias : Root }
        open class Base : Root.Alias
        class Outer { companion object { val Key: Int = 23 } }
        typealias Alias = Outer
        class Child : Base() { fun valid(): Int = Alias.Key }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct InheritedMemberOverloadWithoutDefaultsTests {
    @Test
    func inheritedMemberBindingArgumentsExactlyBeatsNearerDefaultedMember() throws {
        let ctx = try semaContext(from: """
        interface Dec {
            fun describe(value: String): String = "Dec"
        }
        abstract class AbstractDec : Dec {
            open fun describe(value: String, previous: String? = null): String = "AbstractDec"
        }
        class MyDec : AbstractDec()
        open class Base {
            fun describe(value: String): String = "Base"
        }
        open class Mid : Base() {
            open fun describe(value: String, previous: String? = null): String = "Mid"
        }
        fun Base.ext(value: String): String = "Base.ext"
        fun Mid.ext(value: String, previous: String? = null): String = "Mid.ext"

        fun classMember(): String = Mid().describe("ok")
        fun explicitDefault(): String = Mid().describe("ok", null)
        fun interfaceMember(): String = MyDec().describe("ok")
        fun abstractReceiver(d: AbstractDec): String = d.describe("ok")
        fun extensionReceiver(): String = Mid().ext("ok")
        """, includeStdlib: false)
        let owners = try selectedOwners(in: ctx, names: ["describe", "ext"])
        #expect(owners == ["Base", "Mid", "Dec", "Dec", "ext/2"], "\(owners)")
    }

    @Test
    func inheritedFixedMemberCompetesWithNearerVarargAndGenericOverloads() throws {
        let ctx = try semaContext(from: """
        open class VarargBase { fun pick(x: Int): String = "base" }
        class VarargDerived : VarargBase() { fun pick(vararg x: Int): String = "derived" }
        open class GenericBase { fun pick(x: String): String = "base" }
        class GenericDerived : GenericBase() { fun <T> pick(x: T): String = "derived" }

        fun scalar() = VarargDerived().pick(1)
        fun named() = VarargDerived().pick(x = 1)
        fun spread(xs: IntArray) = VarargDerived().pick(*xs)
        fun many() = VarargDerived().pick(1, 2)
        fun empty() = VarargDerived().pick()
        fun concrete() = GenericDerived().pick("a")
        fun inferred() = GenericDerived().pick(1)
        fun explicit() = GenericDerived().pick<String>("a")
        """)
        let owners = try selectedOwners(in: ctx, names: ["pick"])
        #expect(owners == [
            "VarargBase", "VarargBase", "VarargDerived", "VarargDerived", "VarargDerived",
            "GenericBase", "GenericDerived", "GenericDerived",
        ])
    }

    @Test
    func varargsRemainDistinctAfterMethodTypeParameterAlignment() throws {
        let ctx = try semaContext(from: """
        open class Base {
            fun <T> pick(x: T): String = "base"
            open fun sum(vararg x: Int): String = "parent"
        }
        class Derived : Base() {
            fun <R> pick(vararg x: R): String = "derived"
            override fun sum(vararg x: Int): String = "override"
        }

        fun single() = Derived().pick(1)
        fun several() = Derived().pick(1, 2)
        fun overridden() = Derived().sum(1)
        """)
        let owners = try selectedOwners(in: ctx, names: ["pick", "sum"])
        #expect(owners == ["Base", "Derived", "Derived"])
    }

    private func selectedOwners(in ctx: CompilationContext, names: Set<String>) throws -> [String] {
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var owners: [String] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard let binding = sema.bindings.callBinding(for: id),
                  let callee = sema.symbols.symbol(binding.chosenCallee),
                  names.contains(ctx.interner.resolve(callee.name))
            else { continue }
            if let parentID = sema.symbols.parentSymbol(for: callee.id),
               let parent = sema.symbols.symbol(parentID),
               callee.fqName == parent.fqName + [callee.name]
            {
                owners.append(ctx.interner.resolve(parent.name))
            } else {
                let arity = sema.symbols.functionSignature(for: callee.id)?.parameterTypes.count ?? -1
                owners.append("ext/\(arity)")
            }
        }
        return owners
    }
}
