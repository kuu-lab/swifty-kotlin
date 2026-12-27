@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct PropertyDelegateExtensionScopeTests {
    @Test
    func selectsApplicableScopeAndPreservesMemberPriority() throws {
        TestStdlibCache.shared.prepare()
        let source = """
        package kuu2008
        import kotlin.reflect.KProperty
        interface Parser<out T>
        open class Tokenizer
        class DefaultTokenizer : Tokenizer()
        abstract class Grammar<out T> {
            protected operator fun <T> Parser<T>.provideDelegate(thisRef: Grammar<*>, property: KProperty<*>): Parser<T> = this
            protected operator fun <T> Parser<T>.getValue(thisRef: Grammar<*>, property: KProperty<*>): Parser<T> = this
            open val tokenizer: Tokenizer by lazy { DefaultTokenizer() }
        }
        class MemberGrammar {
            protected operator fun Lazy<Int>.getValue(thisRef: MemberGrammar, property: KProperty<*>): Int = 41
            val answer by lazy { 1 }
        }
        class ValueDelegate
        operator fun ValueDelegate.getValue(thisRef: Any?, property: KProperty<*>): Int = 42
        class LexicalGrammar {
            operator fun String.getValue(thisRef: LexicalGrammar, property: KProperty<*>): Int = 0
            val answer by ValueDelegate()
        }
        class WrongArgumentGrammar {
            operator fun ValueDelegate.getValue(thisRef: String, property: KProperty<*>): Int = 0
            val answer by ValueDelegate()
        }
        """
        let ctx = try kirContext(from: source, emit: .executable, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        guard !ctx.diagnostics.hasError else { return }
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        func delegate(for owner: String, property: String) throws -> SymbolID {
            let symbol = try #require(sema.symbols.lookup(
                fqName: ["kuu2008", owner, property].map(interner.intern)
            ))
            return try #require(sema.symbols.delegateGetValueSymbol(for: symbol))
        }
        let lazyGet = try delegate(for: "Grammar", property: "tokenizer")
        #expect(sema.symbols.symbol(lazyGet)?.fqName.dropLast().map(interner.resolve) == ["kotlin"])
        let memberOwner = try #require(sema.symbols.lookup(
            fqName: ["kuu2008", "MemberGrammar"].map(interner.intern)
        ))
        let memberGet = try delegate(for: "MemberGrammar", property: "answer")
        #expect(sema.symbols.memberExtensionOwnerSymbol(for: memberGet) == memberOwner)
        for owner in ["LexicalGrammar", "WrongArgumentGrammar"] {
            let outerGet = try delegate(for: owner, property: "answer")
            #expect(sema.symbols.symbol(outerGet)?.fqName.map(interner.resolve) == ["kuu2008", "getValue"])
        }
    }

    @Test
    func hiddenOverloadDoesNotDisplaceVisibleConvention() throws {
        let source = """
        import kotlin.reflect.KProperty
        class ValueDelegate
        @Deprecated("gone", level = DeprecationLevel.HIDDEN)
        operator fun ValueDelegate.getValue(thisRef: Any?, property: KProperty<*>): Int = 0
        operator fun Any.getValue(thisRef: Any?, property: KProperty<*>): Int = 42
        val answer by ValueDelegate()
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let property = try #require(ctx.symbol("answer"))
        let getValue = try #require(sema.symbols.delegateGetValueSymbol(for: property))
        #expect(sema.symbols.functionSignature(for: getValue)?.receiverType == sema.types.anyType)
    }

    @Test
    func unimportedBundledExtensionRemainsUnavailable() throws {
        let declaration = """
        package hidden.delegate
        import kotlin.reflect.KProperty
        class ValueDelegate
        operator fun ValueDelegate.getValue(thisRef: Any?, property: KProperty<*>): Int = 42
        """
        let usage = """
        import hidden.delegate.ValueDelegate
        import kotlin.reflect.KProperty
        class Grammar {
            operator fun String.getValue(thisRef: Grammar, property: KProperty<*>): Int = 0
            val answer by ValueDelegate()
        }
        """
        try withTemporaryFile(contents: usage) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            _ = ctx.sourceManager.addFile(
                path: "__bundled_delegate.kt", contents: Data(declaration.utf8), origin: .bundledStdlib
            )
            try runSema(ctx)
            #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0103").count == 1,
                    "\(ctx.diagnostics.diagnostics)")
        }
    }
}

/// A `var` override must keep the overridden `var`'s exact type (the property
/// is read and written, so the type is invariant), while a `val` override may
/// narrow it (covariant read). Found via systematic kotlinc-parity probing:
/// kotlinc rejects `override var x: String` over `open var x: Any` ("type of
/// 'var x' doesn't match the type of the overridden 'var' property") but
/// kswiftc previously applied no property-type check at all.
@Suite
struct PropertyTypeOverrideTests {
    private func diagnosticsFor(_ source: String) throws -> [Diagnostic] {
        let inputPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [inputPath],
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        _ = ctx.sourceManager.addFile(path: inputPath, contents: Data(source.utf8))
        try runSema(ctx)
        return ctx.diagnostics.diagnostics
    }

    @Test
    func rejectsVarNarrowingOverride() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open var x: Any = "" }
        class B : A() { override var x: String = "s" }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func rejectsVarWideningOverride() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open var x: String = "" }
        class B : A() { override var x: Any = "s" }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func rejectsValWideningOverride() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open val x: String = "" }
        class B : A() { override val x: Any = "s" }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func acceptsValNarrowingOverride() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open val x: Any = "" }
        class B : A() { override val x: String = "s" }
        """)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func acceptsVarOverValWithSubtype() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open val x: Any = "" }
        class B : A() { override var x: String = "s" }
        """)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func acceptsInferredValOverride() throws {
        let diagnostics = try diagnosticsFor("""
        interface Named { val name: String }
        class C(override val name = "c") : Named
        """)
        #expect(!diagnostics.contains { $0.code == "KSWIFTK-SEMA-OVERRIDE-TYPE" })
    }

    @Test
    func acceptsVarOverrideSameType() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open var x: Any = "" }
        class B : A() { override var x: Any = "s" }
        """)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    /// Overrides whose type comes from an initializer carry a placeholder type
    /// while the open/final/override pass runs, so the same checks have to be
    /// re-applied once body inference publishes the real property type.
    /// kotlinc rejects `override var x = "s"` over `open var x: Any` with
    /// "type of 'var x: String' doesn't match the type of the overridden
    /// 'var' property 'var x: Any'".

    @Test
    func rejectsInferredVarNarrowingOverride() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open var x: Any = "" }
        class B : A() { override var x = "s" }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func rejectsInferredVarWideningOverride() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open var x: String = "" }
        class B : A() { override var x = "s" as Any }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func rejectsInferredValWideningOverride() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open val x: String = "" }
        class B : A() { override val x = "s" as Any }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func acceptsInferredValNarrowingOverride() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open val x: Any = "" }
        class B : A() { override val x = "s" }
        """)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func acceptsInferredVarOverrideSameType() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open var x: String = "" }
        class B : A() { override var x = "s" }
        """)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func acceptsInferredVarOverValNarrowing() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open val x: Any = "" }
        class B : A() { override var x = "s" }
        """)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func rejectsInferredOverrideWhenParentDeclaredFirstAndChildAfter() throws {
        // The parent's explicit type must be found regardless of the order in
        // which property bodies were type-checked.
        let diagnostics = try diagnosticsFor("""
        class B : A() { override var x = "s" }
        open class A { open var x: Any = "" }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func rejectsInferredVarOverrideInsideObjectLiteral() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open var x: Any = "" }
        val o = object : A() { override var x = "s" }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func rejectsInferredVarOverrideInsideLocalClass() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open var x: Any = "" }
        fun f() { class L : A() { override var x = "s" } }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func rejectsInferredValOverrideInsideNestedObjectLiteral() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open val x: String = "" }
        val o = object { val inner = object : A() { override val x = "s" as Any } }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func acceptsInferredValOverrideInsideObjectLiteral() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open val x: Any = "" }
        val o = object : A() { override val x = "s" }
        """)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func acceptsInferredVarOverrideInsideLocalClass() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open var x: String = "" }
        fun f() { class L : A() { override var x = "t" } }
        """)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func rejectsExplicitVarWideningOverInferredParent() throws {
        // Header-time comparison saw the parent's `Any?` placeholder and
        // passed; the deferred pass must re-check against the inferred `Int`.
        let diagnostics = try diagnosticsFor("""
        open class A { open var x = 5 }
        class B : A() { override var x: Any? = null }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func rejectsExplicitValMismatchOverInferredParent() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open val s = "x" }
        class B : A() { override val s: Int = 0 }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func emitsSingleDiagnosticWhenExplicitAndInferredParentsBothFail() throws {
        // `v` fails against both `I2.v` (explicit `String`) and `A2.v`
        // (inferred `String`); kotlinc reports the mismatch once.
        let diagnostics = try diagnosticsFor("""
        interface I2 { val v: String }
        open class A2 { open val v = "s" }
        class C2 : A2(), I2 { override val v: Int = 0 }
        """)
        let mismatches = diagnostics.filter {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-OVERRIDE-TYPE"
        }
        #expect(mismatches.count == 1, "Got: \(diagnostics)")
    }

    @Test
    func acceptsMatchingExplicitVarOverInferredParent() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open var z = 5 }
        class B : A() { override var z: Int = 0 }
        """)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    /// A parent declared over the superclass's type parameters must be
    /// compared through the child's concrete supertype arguments:
    /// `D : Base<String>` sees `Base<T>.x` as `String`, so kotlinc rejects
    /// `override var x: Int` while accepting `override var x: String`.
    @Test
    func rejectsVarOverrideAgainstGenericParent() throws {
        let diagnostics = try diagnosticsFor("""
        abstract class Base<T> { abstract var x: T }
        class D : Base<String>() { override var x: Int = 1 }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func acceptsVarOverrideAgainstGenericParent() throws {
        let diagnostics = try diagnosticsFor("""
        abstract class Base<T> { abstract var x: T }
        class D : Base<String>() { override var x: String = "s" }
        """)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func rejectsValWideningAgainstGenericParent() throws {
        let diagnostics = try diagnosticsFor("""
        abstract class Base<T> { abstract val x: T }
        class D : Base<String>() { override val x: Any = "s" }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func acceptsValNarrowingAgainstGenericParent() throws {
        let diagnostics = try diagnosticsFor("""
        abstract class Base<T> { abstract val x: Any }
        class D : Base<Any>() { override val x: String = "s" }
        """)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func rejectsVarOverrideThroughTransitiveGenericParent() throws {
        let diagnostics = try diagnosticsFor("""
        abstract class Base<T> { abstract var x: T }
        abstract class Mid<S> : Base<S>()
        class D : Mid<Int>() { override var x: String = "s" }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func rejectsVarOverrideAgainstGenericInterface() throws {
        let diagnostics = try diagnosticsFor("""
        interface I<T> { var x: T }
        class D : I<String> { override var x: Int = 1 }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func emitsMutabilityAndTypeErrorsForValOverVarMismatch() throws {
        // kotlinc reports the mutability failure AND the type mismatch for a
        // `val` overriding a `var` with an incompatible type.
        let diagnostics = try diagnosticsFor("""
        open class A { open var x: Int = 0 }
        class B : A() { override val x: String = "" }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-MUTABILITY", in: diagnostics)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func emitsOnlyMutabilityErrorForValOverVarSameType() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open var x: Int = 0 }
        class B : A() { override val x: Int = 0 }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-MUTABILITY", in: diagnostics)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func rendersKotlincSubtypeMessageForValOverride() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open val x: Int = 0 }
        class B : A() { override val x: String = "" }
        """)
        let diag = diagnostics.first { $0.code == "KSWIFTK-SEMA-OVERRIDE-TYPE" }
        #expect(diag?.message == "type of 'val x: String' is not a subtype of overridden property 'val x: Int' defined in 'A'.")
    }

    @Test
    func rendersKotlincMismatchMessageForVarOverride() throws {
        // kotlinc hardcodes the 'var' label even when the overridden property
        // is a `val`.
        let diagnostics = try diagnosticsFor("""
        open class A { open val y: Int = 0 }
        class B : A() { override var y: String = "" }
        """)
        let diag = diagnostics.first { $0.code == "KSWIFTK-SEMA-OVERRIDE-TYPE" }
        #expect(diag?.message == "type of 'var y: String' doesn't match the type of the overridden 'var' property 'val y: Int' defined in 'A'.")
    }
}

extension PropertyTypeOverrideTests {
    @Test
    func contextInitializerKeepsModuleAndFirstDeclarationMapping() {
        let (sema, symbols, types, interner) = makeSemaModule()
        let ast = ASTModule(files: [], arena: ASTArena(), declarationCount: 0, tokenCount: 0)
        let diagnostics = DiagnosticEngine()
        let first = DeclID(rawValue: 1)
        let duplicate = DeclID(rawValue: 2)
        let other = DeclID(rawValue: 3)
        let sharedSymbol = SymbolID(rawValue: 7)
        let otherSymbol = SymbolID(rawValue: 9)
        sema.bindings.bindDecl(first, symbol: sharedSymbol)
        sema.bindings.bindDecl(duplicate, symbol: sharedSymbol)
        sema.bindings.bindDecl(other, symbol: otherSymbol)
        let old = OpenFinalOverrideContext(
            ast: ast, symbols: symbols, bindings: sema.bindings, types: types,
            diagnostics: diagnostics, interner: interner,
            compilationModuleFQN: interner.intern("sample.module"),
            declBySymbol: Dictionary(sema.bindings.declSymbols.map { ($0.value, $0.key) }, uniquingKeysWith: { first, _ in first })
        )
        let context = OpenFinalOverrideContext(
            ast: ast, symbols: symbols, bindings: sema.bindings, types: types,
            diagnostics: diagnostics, interner: interner, compilationModuleName: "sample.module"
        )
        #expect(context.ast === ast)
        #expect(context.symbols === symbols)
        #expect(context.bindings === sema.bindings)
        #expect(context.types === types)
        #expect(context.diagnostics === diagnostics)
        #expect(context.interner === interner)
        #expect(context.compilationModuleFQN == old.compilationModuleFQN)
        #expect(context.declBySymbol == old.declBySymbol)
        #expect(context.declBySymbol.count == 2)
        #expect(context.declBySymbol[otherSymbol] == other)
    }
}
