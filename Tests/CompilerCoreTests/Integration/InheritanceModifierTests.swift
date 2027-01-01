#if canImport(Testing)
import Foundation
import Testing
import TestStdlibCache
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite struct InheritanceModifierTests {

    @Test(arguments: [false, true])
    func testOverloadedOverrideUsesDeclarationSymbol(overrideFirst: Bool) throws {
        TestStdlibCache.shared.prepare()
        let libraryPath = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let removeDeclarations = [
            "fun remove(key: K, value: V): Boolean",
            "override fun remove(key: K): V?",
        ]
        let source = """
        interface CMap<K, V> : MutableMap<K, V> {
            \((overrideFirst ? Array(removeDeclarations.reversed()) : removeDeclarations).joined(separator: "\n"))
        }
        open class Base {
            open fun remove(key: Int): Int = key
            open val value: Int = 1
        }
        open class OpenChild : Base() {
            fun remove(key: Int, value: Int): Boolean = key == value
            override fun remove(key: Int): Int = key + 1
        }
        class FinalChild : Base() {
            fun remove(key: Int, value: Int): Boolean = key == value
            final override fun remove(key: Int): Int = key + 2
        }
        class PropertyChild : Base() {
            fun value(key: Int): Int = key
            override val value: Int = 2
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true, stdlibLibraryPath: libraryPath)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var overrideCount = 0
        for (declID, symbolID) in sema.bindings.declSymbols {
            let symbol = try #require(sema.symbols.symbol(symbolID))
            guard sema.symbols.sourceFileID(for: symbolID).map({ ctx.sourceManager.path(of: $0) }) == ctx.inputPath(),
                  let decl = ast.arena.decl(declID)
            else { continue }
            let modifiers: Modifiers
            switch decl {
            case let .funDecl(fun): modifiers = fun.modifiers
            case let .propertyDecl(property): modifiers = property.modifiers
            default: continue
            }
            #expect(symbol.flags.contains(.overrideMember) == modifiers.contains(.override))
            #expect(symbol.flags.contains(.finalMember) == modifiers.contains(.final))
            if modifiers.contains(.override) { overrideCount += 1 }
        }
        #expect(overrideCount == 4)
    }

    @Test(arguments: [false, true])
    func testOverloadedOverrideStillValidatesSymbolFlags(isFinal: Bool) throws {
        let source = """
        open class Base { open fun remove(key: Int): Int = key }
        class Child : Base() {
            fun remove(key: Int, value: Int): Boolean = key == value
            \(isFinal ? "final " : "")override fun remove(key: Int): Int = key
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let member = try #require(sema.symbols.allSymbols().first {
            $0.fqName.map(ctx.interner.resolve) == ["Child", "remove"]
                && $0.flags.contains(.overrideMember)
        })
        sema.symbols.removeFlags(isFinal ? .finalMember : .overrideMember, for: member.id)
        DataFlowSemaPhase().validateOpenFinalOverride(
            ast: ast,
            symbols: sema.symbols,
            bindings: sema.bindings,
            types: sema.types,
            diagnostics: ctx.diagnostics,
            interner: ctx.interner,
            compilationModuleName: ctx.options.moduleName
        )
        let internalErrors = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-INTERNAL" }
        #expect(internalErrors.count == 1)
        #expect(internalErrors.first?.primaryRange == member.declSite)
    }

    @Test func testInheritanceModifierSema() throws {
        let sources: [String] = [
            // testAbstractOverrideInAbstractClass
            """
            package sample0
                    abstract class Shape {
                        abstract fun area(): Double
                        open fun describe(): String = "Shape"
                    }

                    abstract class Circle : Shape() {
                        abstract override fun area(): Double
                        abstract override fun describe(): String
                    }

            """,

            // testAbstractOverrideInConcreteClass
            """
            package sample1
                    open class Shape {
                        open fun describe(): String = "Shape"
                    }

                    class Circle : Shape() {
                        abstract override fun describe(): String
                    }

            """,

            // testAbstractOverrideOfAbstractMember
            """
            package sample2
                    abstract class Shape {
                        abstract fun area(): Double
                    }

                    abstract class Circle : Shape() {
                        abstract override fun area(): Double
                    }

            """,

            // testFinalOverrideValid
            """
            package sample3
                    open class Shape {
                        open fun describe(): String = "Shape"
                    }

                    class Circle : Shape() {
                        final override fun describe(): String = "Circle"
                    }

            """,

            // testFinalOverrideCannotBeFurtherOverridden
            """
            package sample4
                    open class Shape {
                        open fun describe(): String = "Shape"
                    }

                    class Circle : Shape() {
                        final override fun describe(): String = "Circle"
                    }

                    class ColoredCircle : Circle() {
                        override fun describe(): String = "Colored Circle"
                    }

            """,

            // testAbstractFinalConflict
            """
            package sample5
                    abstract class Shape {
                        abstract final fun area(): Double
                    }

            """,

            // testInterfaceMemberCannotBeFinal
            """
            package sample6
                    interface Shape {
                        final fun area(): Double
                    }

            """,

            // testInterfaceAbstractRedundant
            """
            package sample7
                    interface Shape {
                        abstract fun area(): Double
                    }

            """,

            // testDataClassCannotHaveOpenMembers
            """
            package sample8
                    data class Point(val x: Int, val y: Int) {
                        open fun distance(): Double = 0.0
                    }

            """,

            // testOverrideWithLessVisibility
            """
            package sample9
                    open class Shape {
                        public fun describe(): String = "Shape"
                    }

                    class Circle : Shape() {
                        protected override fun describe(): String = "Circle"
                    }

            """,

            // testOverrideWithSameVisibility
            """
            package sample10
                    open class Shape {
                        protected open fun describe(): String = "Shape"
                    }

                    class Circle : Shape() {
                        protected override fun describe(): String = "Circle"
                    }

            """,

            // testOverrideWithMoreVisibility
            """
            package sample11
                    open class Shape {
                        protected open fun describe(): String = "Shape"
                    }

                    class Circle : Shape() {
                        public override fun describe(): String = "Circle"
                    }

            """,

            // testInternalOverrideOfPublicInSameModule
            """
            package sample12
                    open class Shape {
                        open fun describe(): String = "Shape"
                    }

                    class Circle : Shape() {
                        internal override fun describe(): String = "Circle"
                    }

            """,

            // testOverrideWithCovariantReturnType
            """
            package sample13
                    open class Animal
                    class Dog : Animal()

                    open class Factory {
                        open fun create(): Animal = Animal()
                    }

                    class DogFactory : Factory() {
                        override fun create(): Dog = Dog()
                    }

            """,

            // testOverrideWithIncompatibleReturnType
            """
            package sample14
                    open class Animal
                    open class Plant

                    open class Factory {
                        open fun create(): Animal = Animal()
                    }

                    class PlantFactory : Factory() {
                        override fun create(): Plant = Plant()
                    }

            """,

            // testComplexInheritanceHierarchy
            """
            package sample15
                    abstract class Animal {
                        abstract fun makeSound(): String
                        open fun move(): String = "moving"
                    }

                    abstract class Mammal : Animal() {
                        abstract override fun makeSound(): String
                        final override fun move(): String = "mammal moving"
                    }

                    class Dog : Mammal() {
                        override fun makeSound(): String = "woof"
                        // Cannot override move() because it's final in Mammal
                    }

            """,

            // testOverrideChaining
            """
            package sample16
                    open class Base {
                        open fun method(): String = "base"
                    }

                    open class Middle : Base() {
                        override fun method(): String = "middle" // Implicitly open
                    }

                    class Derived : Middle() {
                        final override fun method(): String = "derived" // Final override
                    }

            """
        ]

        let ctx = try semaContext(from: sources, expecting: [.anySeverity("KSWIFTK-SEMA-MODIFIER-CONFLICT", atLeast: true)], includeStdlib: true)

        // testAbstractOverrideInAbstractClass

        do {
            let sample0Path = ctx.inputPath()
            let sampleDiags = diagnosticsForPath(sample0Path, in: ctx)


                    assertNoDiagnostic("KSWIFTK-SEMA-ABSTRACT-OVERRIDE", in: sampleDiags)
                    #expect(!sampleDiags.hasError)

        }
        // testAbstractOverrideInConcreteClass

        do {
            let sample1Path = ctx.inputPath(1)
            let sampleDiags = diagnosticsForPath(sample1Path, in: ctx)


                    // 'abstract ... in non-abstract class' is owned by
                    // Rule 3a (MODIFIER-CONFLICT) for all abstract
                    // members including overrides.
                    assertHasDiagnostic("KSWIFTK-SEMA-MODIFIER-CONFLICT", in: sampleDiags)

        }
        // testAbstractOverrideOfAbstractMember

        do {
            let sample2Path = ctx.inputPath(2)
            let sampleDiags = diagnosticsForPath(sample2Path, in: ctx)


                    // Kotlin allows an abstract class to keep an inherited abstract member abstract.
                    assertNoDiagnostic("KSWIFTK-SEMA-ABSTRACT-OVERRIDE", in: sampleDiags)
                    #expect(!sampleDiags.hasError)

        }
        // testFinalOverrideValid

        do {
            let sample3Path = ctx.inputPath(3)
            let sampleDiags = diagnosticsForPath(sample3Path, in: ctx)


                    assertNoDiagnostic("KSWIFTK-SEMA-MODIFIER-CONFLICT", in: sampleDiags)
                    #expect(!sampleDiags.hasError)

        }
        // testFinalOverrideCannotBeFurtherOverridden

        do {
            let sample4Path = ctx.inputPath(4)
            let sampleDiags = diagnosticsForPath(sample4Path, in: ctx)


                    assertHasDiagnostic("KSWIFTK-SEMA-FINAL", in: sampleDiags)

        }
        // testAbstractFinalConflict

        do {
            let sample5Path = ctx.inputPath(5)
            let sampleDiags = diagnosticsForPath(sample5Path, in: ctx)


                    // Class-level abstract/final conflict is now reported as
                    // kotlinc-style bidirectional incompatible-modifier errors.
                    assertHasDiagnostic("KSWIFTK-SEMA-0402", in: sampleDiags)

        }
        // testInterfaceMemberCannotBeFinal

        do {
            let sample6Path = ctx.inputPath(6)
            let sampleDiags = diagnosticsForPath(sample6Path, in: ctx)


                    assertHasDiagnostic("KSWIFTK-SEMA-MODIFIER-CONFLICT", in: sampleDiags)

        }
        // testInterfaceAbstractRedundant

        do {
            let sample7Path = ctx.inputPath(7)
            let sampleDiags = diagnosticsForPath(sample7Path, in: ctx)


                    assertHasDiagnostic("KSWIFTK-SEMA-REDUNDANT-MODIFIER", in: sampleDiags)

        }
        // testDataClassCannotHaveOpenMembers

        do {
            let sample8Path = ctx.inputPath(8)
            let sampleDiags = diagnosticsForPath(sample8Path, in: ctx)


                    assertHasDiagnostic("KSWIFTK-SEMA-MODIFIER-CONFLICT", in: sampleDiags)

        }
        // testOverrideWithLessVisibility

        do {
            let sample9Path = ctx.inputPath(9)
            let sampleDiags = diagnosticsForPath(sample9Path, in: ctx)


                    assertHasDiagnostic("KSWIFTK-SEMA-0478", in: sampleDiags)

        }
        // testOverrideWithSameVisibility

        do {
            let sample10Path = ctx.inputPath(10)
            let sampleDiags = diagnosticsForPath(sample10Path, in: ctx)


                    assertNoDiagnostic("KSWIFTK-SEMA-0478", in: sampleDiags)
                    assertNoDiagnostic("KSWIFTK-SEMA-0479", in: sampleDiags)
                    #expect(!sampleDiags.hasError)

        }
        // testOverrideWithMoreVisibility

        do {
            let sample11Path = ctx.inputPath(11)
            let sampleDiags = diagnosticsForPath(sample11Path, in: ctx)


                    assertNoDiagnostic("KSWIFTK-SEMA-0478", in: sampleDiags)
                    assertNoDiagnostic("KSWIFTK-SEMA-0479", in: sampleDiags)
                    #expect(!sampleDiags.hasError)

        }
        // testInternalOverrideOfPublicInSameModule
        // KUU-4153: kotlinc rejects narrowing to `internal` even within
        // the same module (CANNOT_WEAKEN_ACCESS_PRIVILEGE).

        do {
            let sample12Path = ctx.inputPath(12)
            let sampleDiags = diagnosticsForPath(sample12Path, in: ctx)


                    assertHasDiagnostic("KSWIFTK-SEMA-0478", in: sampleDiags)

        }
        // testOverrideWithCovariantReturnType

        do {
            let sample13Path = ctx.inputPath(13)
            let sampleDiags = diagnosticsForPath(sample13Path, in: ctx)


                    assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: sampleDiags)
                    #expect(!sampleDiags.hasError)

        }
        // testOverrideWithIncompatibleReturnType

        do {
            let sample14Path = ctx.inputPath(14)
            let sampleDiags = diagnosticsForPath(sample14Path, in: ctx)


                    assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-RETURN", in: sampleDiags)

        }
        // testComplexInheritanceHierarchy

        do {
            let sample15Path = ctx.inputPath(15)
            let sampleDiags = diagnosticsForPath(sample15Path, in: ctx)


                    assertNoDiagnostic("KSWIFTK-SEMA-ABSTRACT-OVERRIDE", in: sampleDiags)
                    assertNoDiagnostic("KSWIFTK-SEMA-MODIFIER-CONFLICT", in: sampleDiags)
                    #expect(!sampleDiags.hasError)

        }
        // testOverrideChaining

        do {
            let sample16Path = ctx.inputPath(16)
            let sampleDiags = diagnosticsForPath(sample16Path, in: ctx)


                    assertNoDiagnostic("KSWIFTK-SEMA-FINAL", in: sampleDiags)
                    #expect(!sampleDiags.hasError)

        }
    }


    @Test func abstractOnRuntimeBridgeFunctionIsNotRedundant() throws {
        let source = """
        interface Bridge {
            @KsSymbolName("__bridge_count")
            abstract fun count(): Int
            abstract fun plain(): Int
            @KsSymbolName("__bridge_size")
            abstract val size: Int
        }
        """
        let ctx = try semaContext(
            from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0007", atLeast: true)], includeStdlib: false
        )
        let messages = ctx.diagnostics.diagnostics
            .filter { $0.code == "KSWIFTK-SEMA-REDUNDANT-MODIFIER" }
            .map(\.message)
            .sorted()
        #expect(messages.count == 2, "\(messages)")
        #expect(messages.first?.hasPrefix("'plain'") == true, "\(messages)")
        #expect(messages.last?.hasPrefix("'size'") == true, "\(messages)")
    }

    @Test func testInterfaceMemberCannotBeProtected() throws {
        let sources: [String] = [
            // protected member function
            """
            interface Iface {
                protected fun hidden(): String = "h"
            }
            """,
            // protected member property
            """
            interface Iface {
                protected val value: Int get() = 1
            }
            """,
            // protected nested class
            """
            interface Iface {
                protected class Nested
            }
            """,
            // protected nested interface
            """
            interface Iface {
                protected interface Nested
            }
            """,
            // protected nested object
            """
            interface Iface {
                protected object Obj
            }
            """,
            // protected companion object
            """
            interface Iface {
                protected companion object
            }
            """,
            // protected nested typealias
            """
            interface Iface {
                protected typealias Alias = String
            }
            """,
            // control: protected members inside classes stay legal
            """
            open class Base {
                protected fun hidden(): String = "h"
                protected val value: Int = 1
                protected class Nested
            }
            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)

            for index in 0..<7 {
                let sampleDiags = diagnosticsForPath(paths[index], in: ctx)
                assertHasDiagnostic("KSWIFTK-SEMA-MODIFIER-CONFLICT", in: sampleDiags)
            }
            let controlDiags = diagnosticsForPath(paths[7], in: ctx)
            assertNoDiagnostic("KSWIFTK-SEMA-MODIFIER-CONFLICT", in: controlDiags)
            #expect(!controlDiags.hasError)
        }
    }

    // KUU-3255: interfaces never list `kotlin.Any` in directSupertypes, but
    // redeclaring toString/equals/hashCode — or a parent-interface member —
    // without `override` still hides a supertype member like kotlinc reports.
    @Test func testInterfaceMemberHidingSupertypeRequiresOverride() throws {
        let rejectingSources: [String] = [
            """
            interface Named {
                fun toString(): String
            }
            """,
            """
            interface Eq {
                fun equals(other: Any?): Boolean
            }
            """,
            """
            interface H {
                fun hashCode(): Int
            }
            """,
            """
            interface I { fun foo() }
            interface J : I { fun foo() }
            """,
        ]
        let acceptingSources: [String] = [
            """
            interface WithOverride {
                override fun toString(): String
            }
            """,
            """
            interface OverloadOnly {
                fun toString(x: Int): String
            }
            """,
            """
            interface Base { fun foo() }
            interface Child : Base { override fun foo() }
            """,
        ]

        try withTemporaryFiles(contents: rejectingSources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            for path in paths {
                let sampleDiags = diagnosticsForPath(path, in: ctx)
                assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: sampleDiags)
            }
        }

        try withTemporaryFiles(contents: acceptingSources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            for path in paths {
                let sampleDiags = diagnosticsForPath(path, in: ctx)
                assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: sampleDiags)
                #expect(!sampleDiags.hasError)
            }
        }
    }

    // KUU-3515: interface member extensions on Any shadow Any members but do not override them.
    @Test func testAnyMemberExtensionsDoNotRequireOverrideWhenInheritedByDataClass() throws {
        let source = """
        interface A {
            fun Any.equals(other: Any?): Boolean = false
            fun Any.hashCode(): Int = 0
            fun Any.toString(): String = ""
        }

        data class B(val x: Int) : A
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let sampleDiags = diagnosticsForPath(ctx.inputPath(), in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: sampleDiags)
        #expect(!sampleDiags.hasError, "Unexpected diagnostics: \(sampleDiags)")
    }

    // KUU-3601: nullable-receiver member extensions declared inside an interface
    // or class never hide kotlin.Any members — members always win over
    // extensions, so no `override` modifier is required. A member extension that
    // re-declares a supertype's member extension does still hide it, matching
    // kotlinc (JetBrains
    // codegen/box/extensionFunctions/memberExtensionEqualsHashCodeToStringInInterface.kt).
    @Test func testNullableAnyMemberExtensionsDoNotHideAnyMembers() throws {
        let acceptingSources = [
            """
            interface AssertDSL {
                infix fun Any?.equals(other: Any?) {
                }

                fun Any?.toString(): String = ""
                fun Any?.hashCode(): Int = 0
            }

            class C(val x: Int) : AssertDSL
            """,
            """
            class Holder {
                fun Any?.toString(): String = ""
                fun Any?.hashCode(): Int = 0
            }
            """,
            """
            open class Base {
                open fun Any?.toString(): String = ""
            }
            class Impl : Base() {
                override fun Any?.toString(): String = ""
            }
            """,
        ]
        // A member extension re-declared in a subtype still hides the
        // supertype's member extension and therefore needs `override`.
        let rejectingSources = [
            """
            interface A { fun Any?.toString(): String = "a" }
            interface B : A { fun Any?.toString(): String = "b" }
            """,
            """
            open class P { open fun Any?.toString(): String = "p" }
            class C : P() { fun Any?.toString(): String = "c" }
            """,
        ]
        try withTemporaryFiles(contents: acceptingSources + rejectingSources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)

            for path in paths.prefix(acceptingSources.count) {
                let sampleDiags = diagnosticsForPath(path, in: ctx)
                assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: sampleDiags)
                #expect(!sampleDiags.hasError, "Unexpected diagnostics: \(sampleDiags)")
            }
            for path in paths.suffix(rejectingSources.count) {
                let sampleDiags = diagnosticsForPath(path, in: ctx)
                assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: sampleDiags)
            }
        }
    }

    // KUU-3656: an abstract member extension declared on an interface must be
    // implemented by concrete implementors, exactly like a regular abstract
    // member. Member extensions and regular members are distinct override
    // families: `Any.toString()` never satisfies an `Any?.toString()`
    // requirement, and a regular `override fun toString()` does not either.
    @Test func testAbstractMemberExtensionInInterfaceMustBeImplemented() throws {
        // Every sample uses unique top-level names: all files share one
        // compilation, so reusing `I`/`C` would duplicate declarations and let
        // requirements leak across samples.
        let rejectingSources = [
            // The reported case: the member extension's name collides with a
            // concrete kotlin.Any member.
            """
            interface MissingToString { fun Any?.toString(): String }
            class MissesToString : MissingToString
            """,
            // A name with no kotlin.Any namesake is required too.
            """
            interface MissingFoo { fun Any?.foo(): String }
            class MissesFoo : MissingFoo
            """,
            // Member-extension properties are required as well.
            """
            interface MissingTag { val Any?.tag: String }
            class MissesTag : MissingTag
            """,
            // A regular member override does not implement the member
            // extension requirement.
            """
            interface RegularDoesNotCount { fun Any?.toString(): String }
            class OverridesRegular : RegularDoesNotCount {
                override fun toString(): String = "c"
            }
            """,
            // The obligation flows through an abstract intermediate class to
            // the first concrete subclass.
            """
            interface Deferred { fun Any?.toString(): String }
            abstract class Defers : Deferred
            class ConcreteSubclass : Defers()
            """,
            // Objects are checked the same way.
            """
            interface ObjectMissing { fun Any?.toString(): String }
            object ConcreteObject : ObjectMissing
            """,
        ]
        let acceptingSources = [
            // Declaring the abstract member extension is legal on the
            // interface itself.
            """
            interface DeclaresOnly { fun Any?.toString(): String }
            fun inspect(i: DeclaresOnly): DeclaresOnly = i
            """,
            // A member-extension override satisfies the requirement.
            """
            interface OverridesExtension { fun Any?.toString(): String }
            class ProvidesExtension : OverridesExtension {
                override fun Any?.toString(): String = "c"
            }
            """,
            // Abstract classes may defer the requirement.
            """
            interface DeferredOk { fun Any?.toString(): String }
            abstract class StaysAbstract : DeferredOk
            """,
            // A concrete member extension inherited from another supertype
            // satisfies the requirement.
            """
            interface NeedsExtension { fun Any?.toString(): String }
            open class ProvidesInherited { fun Any?.toString(): String = "b" }
            class InheritsExtension : ProvidesInherited(), NeedsExtension
            """,
            // An intermediate interface may provide the implementation.
            """
            interface NeedsViaChild { fun Any?.toString(): String }
            interface ProvidesViaChild : NeedsViaChild { override fun Any?.toString(): String = "j" }
            class UsesChildInterface : ProvidesViaChild
            """,
        ]
        try withTemporaryFiles(contents: rejectingSources + acceptingSources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)

            for path in paths.prefix(rejectingSources.count) {
                let sampleDiags = diagnosticsForPath(path, in: ctx)
                assertHasDiagnostic("KSWIFTK-SEMA-ABSTRACT", in: sampleDiags)
            }
            for path in paths.suffix(acceptingSources.count) {
                let sampleDiags = diagnosticsForPath(path, in: ctx)
                assertNoDiagnostic("KSWIFTK-SEMA-ABSTRACT", in: sampleDiags)
                #expect(!sampleDiags.hasError, "Unexpected diagnostics: \(sampleDiags)")
            }
        }
    }

    @Test func testInternalOverrideOfPublicFromOtherModule() throws {
        let source = """
        open class Shape {
            open fun describe(): String = "Shape"
        }

        class Circle : Shape() {
            internal override fun describe(): String = "Circle"
        }
        """
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try runFrontend(ctx)

        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        let bindings = BindingTable()
        let fileScopes = phase.buildFileScopes(
            ast: try #require(ctx.ast),
            symbols: symbols,
            interner: ctx.interner
        )
        phase.collectAllHeaders(
            ast: try #require(ctx.ast),
            fileScopes: fileScopes,
            symbols: symbols,
            types: types,
            bindings: bindings,
            ctx: ctx
        )
        phase.assignCompilationModuleFQNames(
            symbols: symbols,
            moduleName: ctx.options.moduleName,
            interner: ctx.interner
        )
        phase.bindInheritanceEdges(
            ast: try #require(ctx.ast),
            symbols: symbols,
            bindings: bindings,
            types: types,
            interner: ctx.interner
        )

        let shapeID = try #require(symbols.lookup(fqName: [ctx.interner.intern("Shape")]))
        let shapeSymbol = try #require(symbols.symbol(shapeID))
        #expect(shapeSymbol.kind == .class)
        let otherModule = ctx.interner.intern("OtherModule")
        symbols.setModuleFQN(otherModule, for: shapeSymbol.id)
        let describeID = try #require(symbols.lookup(fqName: shapeSymbol.fqName + [ctx.interner.intern("describe")]))
        #expect(symbols.symbol(describeID)?.kind == .function)
        symbols.setModuleFQN(otherModule, for: describeID)

        phase.validateOpenFinalOverride(
            ast: try #require(ctx.ast),
            symbols: symbols,
            bindings: bindings,
            types: types,
            diagnostics: ctx.diagnostics,
            interner: ctx.interner,
            compilationModuleName: ctx.options.moduleName
        )

        // KUU-4153: the partial-order check reports `internal` narrowing of a
        // `public` member first — the same CANNOT_WEAKEN_ACCESS_PRIVILEGE
        // factory kotlinc emits — before the module-boundary rule is reached.
        assertHasDiagnostic("KSWIFTK-SEMA-0478", in: ctx)
    }


    @Test func testImportedLibrarySymbolsReceiveModuleFQN() throws {
        let fm = FileManager.default
        let libDir = fm.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "BaseLib",
          "metadata": "metadata.bin"
        }
        """
        let records = [MetadataRecord(
            kind: .class, mangledName: "_kk_Base", fqName: "base.Base", declaredFieldCount: 0,
            declaredInstanceSizeWords: 2, declaredVtableSize: 0, declaredItableSize: 0
        )]
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try MetadataEncoder().serializeCompactIndexed(records)
            .write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "DerivedLib",
                emit: .kirDump,
                searchPaths: [libDir.path],
                includeStdlib: true
            )

            let symbols = SymbolTable()
            let types = TypeSystem()
            let diagnostics = DiagnosticEngine()
            let inlineFns = ImportedInlineFunctionStore()
            _ = DataFlowSemaPhase().loadImportedLibrarySymbols(
                options: ctx.options,
                symbols: symbols,
                types: types,
                diagnostics: diagnostics,
                interner: ctx.interner,
                importedInlineFunctions: inlineFns
            )

            let baseID = try #require(symbols.lookup(fqName: ["base", "Base"].map(ctx.interner.intern)))
            #expect(symbols.symbol(baseID)?.kind == .class)
            #expect(symbols.moduleFQN(for: baseID) == ctx.interner.intern("BaseLib"))
        }
    }

    @Test func testValCannotOverrideVar() throws {
        let sources: [String] = [
            // val cannot override var (KUU-2993)
            """
            package sample0
            open class P { open var v = 1 }
            class C : P() { override val v = 2 }
            """,
            // var property in an interface is still a var override target
            """
            package sample1
            interface I { var v: Int }
            class C : I { override val v = 2 }
            """,
            // final var reports the final-override error plus the mutability error
            """
            package sample2
            open class P { var v = 1 }
            class C : P() { override val v = 2 }
            """,
            // a primary-constructor val cannot override a var either
            """
            package sample3
            open class P { open var v = 1 }
            class C(override val v: Int) : P()
            """,
            // the val must satisfy every overridden member, not only the first match
            """
            package sample4
            interface A { var v: Int }
            interface B { val v: Int }
            class C : A, B { override val v = 2 }
            """,
            // controls: var-over-val, var-over-var and val-over-val are all legal
            """
            package sample5
            open class P { open val v = 1 }
            class C : P() { override var v = 2 }
            """,
            """
            package sample6
            open class P { open var v = 1 }
            class C : P() { override var v = 2 }
            """,
            """
            package sample7
            open class P { open val v = 1 }
            class C : P() { override val v = 2 }
            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)

            for index in 0..<5 {
                let sampleDiags = diagnosticsForPath(paths[index], in: ctx)
                assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-MUTABILITY", in: sampleDiags)
            }
            let finalVarDiags = diagnosticsForPath(paths[2], in: ctx)
            assertHasDiagnostic("KSWIFTK-SEMA-FINAL", in: finalVarDiags)

            for index in 5..<8 {
                let sampleDiags = diagnosticsForPath(paths[index], in: ctx)
                assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-MUTABILITY", in: sampleDiags)
                #expect(!sampleDiags.hasError)
            }
        }
    }

    @Test func testValOverVarMutabilityMessageRendersSignatures() throws {
        // kotlinc renders both full property signatures in this diagnostic,
        // including inferred types that header-time checks saw as
        // placeholders.
        let sources: [String] = [
            "package s0\nopen class A { open var x: Int = 0 }\nclass B : A() { override val x: Int = 1 }",
            // inferred child type is resolved before the deferred check renders it
            "package s1\nopen class A { open var x: Int = 0 }\nclass B : A() { override val x = 1 }",
            // inferred parent type likewise
            "package s2\nopen class A { open var x = 0 }\nclass B : A() { override val x: Int = 1 }",
            // generic signatures render source names, not Class#ids
            "package s3\nopen class A { open var xs: List<Int> = listOf() }\nclass B : A() { override val xs: List<Int> = listOf() }",
            // an inferred first parent is the reported pair, not a later explicit one
            "package s4\nopen class A { open var x = 0 }\ninterface I { var x: Int }\nclass B : A(), I { override val x: Int = 1 }",
        ]
        let expectations: [String] = [
            "'var' property 'var x: Int' defined in 'A' cannot be overridden by 'val' property 'val x: Int'.",
            "'var' property 'var x: Int' defined in 'A' cannot be overridden by 'val' property 'val x: Int'.",
            "'var' property 'var x: Int' defined in 'A' cannot be overridden by 'val' property 'val x: Int'.",
            "'var' property 'var xs: List<Int>' defined in 'A' cannot be overridden by 'val' property 'val xs: List<Int>'.",
            "'var' property 'var x: Int' defined in 'A' cannot be overridden by 'val' property 'val x: Int'.",
        ]
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            for (index, expected) in expectations.enumerated() {
                let diags = diagnosticsForPath(paths[index], withCode: "KSWIFTK-SEMA-OVERRIDE-MUTABILITY", in: ctx)
                #expect(diags.count == 1, "sample \(index) diagnostics: \(diags.map(\.message))")
                #expect(diags.first?.message == expected, "sample \(index) message: \(diags.first?.message ?? "<none>")")
            }
        }
    }

    @Test func companionObjectInsideInnerClassIsRejected() throws {
        let sources = [
            "package s0\nclass O { inner class I { companion object { fun f() = 1 } } }",
            "package s1\nclass O { class N { companion object { fun f() = 1 } } }",
            "package s2\nclass O { inner class I { object K { fun f() = 1 } } }",
        ]
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            assertHasDiagnostic("KSWIFTK-SEMA-INNER-COMPANION", in: diagnosticsForPath(paths[0], in: ctx))
            for index in 1..<3 {
                assertNoDiagnostic("KSWIFTK-SEMA-INNER-COMPANION", in: diagnosticsForPath(paths[index], in: ctx))
            }
        }
    }
}
#endif
