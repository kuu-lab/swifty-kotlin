#if canImport(Testing)
@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

/// Built-in compiler plugins (`-P plugin:<id>:<key>=<value>`): the no-arg
/// plugin synthesizes a public zero-argument constructor on annotated
/// classes, matching kotlinc's `kotlin-noarg`.
@Suite
struct CompilerPluginNoArgTests {

    private let pluginFlag = "plugin:org.jetbrains.kotlin.noarg:annotation=com.example.Entity"

    private let source = """
    package com.example

    annotation class Entity

    @Entity
    class Foo(val id: Int) {
        var counter = 0
        init { counter = 42 }
    }
    """

    private func zeroArgConstructorSymbols(in ctx: CompilationContext, className: String = "Foo") throws -> [SymbolID] {
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let classFQName = [
            interner.intern("com"), interner.intern("example"), interner.intern(className),
        ]
        guard let classSymbol = sema.symbols.lookup(fqName: classFQName) else {
            return []
        }
        return sema.symbols.lookupAll(fqName: classFQName + [interner.intern("<init>")]).filter {
            sema.symbols.parentSymbol(for: $0) == classSymbol
                && sema.symbols.symbol($0)?.kind == .constructor
                && sema.symbols.functionSignature(for: $0)?.parameterTypes.isEmpty == true
        }
    }

    @Test
    func testGeneratesZeroArgConstructor() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: [source], emit: .executable, frontendFlags: [pluginFlag], includeStdlib: true, allowDefaultStdlibLibrary: true)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "noarg plugin must not break compilation: \(errors.map { "\($0.code): \($0.message)" }.joined(separator: " | "))")

        let ctors = try zeroArgConstructorSymbols(in: ctx)
        #expect(ctors.count == 1, "expected exactly one plugin-generated zero-arg constructor")
        let sema = try #require(ctx.sema)
        #expect(sema.pluginGeneratedConstructors[ctors[0]] != nil)
        // kotlinc marks the generated constructor @Deprecated(HIDDEN) so
        // Kotlin call resolution cannot select it.
        #expect(sema.symbols.annotations(for: ctors[0]).contains {
            $0.annotationFQName == "kotlin.Deprecated" && $0.arguments.contains("level=HIDDEN")
        })
    }

    @Test
    func testWithoutPluginFlagNoZeroArgConstructor() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: [source], emit: .executable, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(try zeroArgConstructorSymbols(in: ctx).isEmpty)
    }

    @Test
    func testSkipsPrimaryWithAllDefaultParameters() throws {
        let source = """
        package com.example

        annotation class Entity

        @Entity
        class Foo(val id: Int = 0)
        """
        let ctx = try semaContext(from: [source], emit: .kirDump, frontendFlags: [pluginFlag], includeStdlib: true)
        // The built-in all-defaults no-arg constructor already covers
        // this class; the plugin must not add a second <init>()V.
        let sema = try #require(ctx.sema)
        #expect(sema.pluginGeneratedConstructors.isEmpty)
    }

    @Test
    func testLeanOverlapRulesSecondaryDefaultsAndOwnerIsolation() throws {
        let source = """
        package com.example

        annotation class Entity

        class Other {
            constructor()
        }

        @Entity
        class Foo(val id: Int) {
            constructor(id: Int = 0, extra: Int = 0) : this(id)
        }
        """
        try withTemporaryFiles(contents: [source]) { paths in
            let ctx = makeCompilationContext(
                inputs: paths,
                emit: .kirDump,
                frontendFlags: [pluginFlag],
                includeStdlib: false
            )
            try runSema(ctx)
            let errors = diagnosticsForPath(paths[0], in: ctx).filter { $0.severity == .error }
            #expect(errors.isEmpty, "unexpected errors: \(errors.map { "\($0.code): \($0.message)" }.joined(separator: " | "))")
            #expect(try zeroArgConstructorSymbols(in: ctx).count == 1)
            let sema = try #require(ctx.sema)
            #expect(sema.pluginGeneratedConstructors.count == 1)
        }
    }

    @Test
    func testSkipsWhenExplicitZeroArgConstructorExists() throws {
        let source = """
        package com.example

        annotation class Entity

        @Entity
        class Foo(val id: Int) {
            constructor() : this(0)
        }
        """
        let ctx = try semaContext(from: [source], emit: .kirDump, frontendFlags: [pluginFlag], includeStdlib: true)
        let sema = try #require(ctx.sema)
        #expect(sema.pluginGeneratedConstructors.isEmpty)
    }

    @Test
    func testSuperWithoutZeroArgConstructorErrors() throws {
        let source = """
        package com.example

        annotation class Entity

        open class Base(val b: Int)

        @Entity
        class Child(val x: Int) : Base(0)
        """
        try withTemporaryFiles(contents: [source]) { paths in
            let ctx = makeCompilationContext(
                inputs: paths,
                emit: .kirDump,
                frontendFlags: [pluginFlag],
                includeStdlib: true
            )
            try runSema(ctx)
            let errors = diagnosticsForPath(paths[0], in: ctx).filter { $0.severity == .error }
            #expect(
                errors.contains { $0.message.contains("zero-argument constructor was not found in the superclass") },
                "expected the no-arg plugin's superclass diagnostic, got: \(errors.map { "\($0.code): \($0.message)" }.joined(separator: " | "))"
            )
        }
    }

    @Test
    func testGeneratedConstructorReachesKIR() throws {
        let ctx = try kirContext(from: [source], emit: .kirDump, frontendFlags: [pluginFlag], includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "KIR lowering must accept the plugin constructor: \(errors.map { "\($0.code): \($0.message)" }.joined(separator: " | "))")
        let kir = try #require(ctx.kir)
        let ctors = try zeroArgConstructorSymbols(in: ctx)
        #expect(ctors.count == 1)
        let function = try #require(kir.arena.function(for: ctors[0]))
        // KIR constructor functions carry the implicit receiver as their
        // only parameter when the signature has no value parameters.
        #expect(function.params.count == 1)
        let sema = try #require(ctx.sema)
        #expect(sema.pluginGeneratedConstructors[ctors[0]]?.runsInitializers == false)
        let containsInitConstant = function.body.contains { instruction in
            if case let .constValue(_, value) = instruction, value == .intLiteral(42) {
                return true
            }
            return false
        }
        #expect(!containsInitConstant, "default no-arg constructor must skip property initializers and init blocks")
    }

    @Test
    func testInvokeInitializersFlagRunsInitializersInKIR() throws {
        let invokeFlag = "plugin:org.jetbrains.kotlin.noarg:invokeInitializers=true"
        let ctx = try kirContext(from: [source], emit: .kirDump, frontendFlags: [pluginFlag, invokeFlag], includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "KIR lowering must accept the plugin constructor with invokeInitializers: \(errors.map { "\($0.code): \($0.message)" }.joined(separator: " | "))")
        let kir = try #require(ctx.kir)
        let ctors = try zeroArgConstructorSymbols(in: ctx)
        #expect(ctors.count == 1)
        let sema = try #require(ctx.sema)
        #expect(sema.pluginGeneratedConstructors[ctors[0]]?.runsInitializers == true)

        let function = try #require(kir.arena.function(for: ctors[0]))
        #expect(function.params.count == 1)
        let containsInitConstant = function.body.contains { instruction in
            if case let .constValue(_, value) = instruction, value == .intLiteral(42) {
                return true
            }
            return false
        }
        #expect(containsInitConstant, "invokeInitializers=true must emit property initializers and init blocks")
    }

    @Test
    func testGeneratedConstructorIsHiddenFromKotlinCalls() throws {
        let callSource = """
        package com.example

        annotation class Entity

        @Entity
        class Foo(val id: Int)

        fun test() {
            val f = Foo()
        }
        """
        let ctx = try semaContext(from: [callSource], expecting: [.error(atLeast: true)], emit: .kirDump, frontendFlags: [pluginFlag], includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(!errors.contains { $0.code == "KSWIFTK-SEMA-DEPRECATED" }, "Synthetic constructor must be hidden from lookup, not emitted as deprecated")
        #expect(errors.contains { $0.message.contains("parameter") || $0.code.contains("PARAMETER") || $0.code.contains("ARGUMENT") || $0.code.contains("UNRESOLVED") })
    }
}

extension CompilerPluginNoArgTests {

    @Test
    func testLeanSuperConstructorBindsShortestActualConstructor() throws {
        let ctx = try semaContext(
            from: """
            package com.example

            annotation class Entity
            interface Marker
            expect open class Base<T>(value: T?, marker: Int)

            @Entity
            class Child(value: String) : Marker, Base<String>(value, 0)

            actual open class Base<T> actual constructor(value: T?, marker: Int) {
                constructor(marker: Int = 1) : this(value = null, marker = marker)
                constructor(marker: String = "default", count: Int = 1) : this(value = null, marker = count)
            }
            """,
            frontendFlags: ["plugin:org.jetbrains.kotlin.noarg:annotation=com.example.Entity"],
            includeStdlib: false
        )
        let sema = try #require(ctx.sema)
        #expect(sema.pluginGeneratedConstructors.count == 1)
        let synthesized = try #require(sema.pluginGeneratedConstructors.keys.first)
        let binding = try #require(sema.bindings.constructorDelegationCallBinding(for: synthesized))
        let owner = try #require(sema.symbols.parentSymbol(for: binding.chosenCallee))
        #expect(sema.symbols.symbol(owner)?.flags.contains(.actualDeclaration) == true)
        #expect(sema.symbols.functionSignature(for: binding.chosenCallee)?.parameterTypes.count == 1)
        #expect(binding.substitutedTypeArguments == [sema.types.stringType])
    }
}

extension CompilerPluginNoArgTests {

    private func runNoArg(
        source: String,
        className: String
    ) throws -> (sema: SemaModule, generated: Int) {
        let ctx = try semaContext(from: source, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let interner = ctx.interner
        let classFQName = [interner.intern("com"), interner.intern("example"), interner.intern(className)]
        let classID = try #require(sema.symbols.lookup(fqName: classFQName))
        let initName = interner.intern("<init>")
        let unsigned = sema.symbols.define(
            kind: .constructor,
            name: initName,
            fqName: classFQName + [initName],
            declSite: nil,
            visibility: .public
        )
        sema.symbols.setParentSymbol(classID, for: unsigned)
        #expect(sema.symbols.functionSignature(for: unsigned) == nil)

        let context = CompilerPluginSemaContext(
            ast: ast,
            symbols: sema.symbols,
            types: sema.types,
            bindings: sema.bindings,
            diagnostics: ctx.diagnostics,
            interner: interner,
            pluginConfig: CompilerPluginConfig.parse(
                frontendFlags: ["plugin:org.jetbrains.kotlin.noarg:annotation=com.example.Entity"]
            ),
            sema: sema
        )
        let before = sema.pluginGeneratedConstructors.count
        NoArgPlugin().applyPostInheritanceSemaTransform(context)
        return (sema, sema.pluginGeneratedConstructors.count - before)
    }

    @Test
    func testConstructorWithoutSignatureDoesNotHideExistingZeroArgConstructor() throws {
        let result = try runNoArg(
            source: """
            package com.example

            annotation class Entity

            @Entity
            class Foo(val id: Int) {
                constructor() : this(0)
            }
            """,
            className: "Foo"
        )
        #expect(result.generated == 0)
    }

    @Test
    func testConstructorWithoutSignatureStillGetsPluginConstructor() throws {
        let result = try runNoArg(
            source: """
            package com.example

            annotation class Entity

            @Entity
            class Foo(val id: Int)
            """,
            className: "Foo"
        )
        #expect(result.generated == 1)
    }
}
#endif
