@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport
import CompilerCore

@Suite
struct ObjectLiteralOperatorInheritanceLeanTests {
    @Test
    func inheritsSequenceAndIteratorOperators() throws {
        let ctx = try semaContext(from: """
        fun sum(): Int {
            val sequence = object : Sequence<Int> {
                override fun iterator(): Iterator<Int> = object : Iterator<Int> {
                    private var value = 0
                    override fun hasNext(): Boolean = value < 2
                    override fun next(): Int { value++; return value }
                }
            }
            var total = 0
            for (value in sequence) {
                total += value
            }
            return total
        }
        """, includeStdlib: false)

        let members = try objectLiteralFunctions(ctx)
        #expect(members.map { ctx.interner.resolve($0.name) }.sorted() == ["hasNext", "iterator", "next"])
        #expect(members.allSatisfy { $0.flags.contains(.operatorFunction) })
    }

    @Test
    func inheritsThroughDiamondAndChecksArityAndOperatorModifier() throws {
        let ctx = try semaContext(from: """
        interface Root {
            operator fun get(index: Int): Int
            fun get(row: Int, column: Int): Int
            fun contains(value: Int): Boolean
        }
        interface Left : Root
        interface Right : Root

        fun read(): Int {
            val diamond = object : Left, Right {
                override fun get(index: Int): Int = index
                override fun get(row: Int, column: Int): Int = row + column
                override fun contains(value: Int): Boolean = value == 0
                operator fun unaryMinus(): Int = 1
            }
            return diamond[7] + diamond.get(2, 3) - (-diamond)
        }
        """, includeStdlib: false)

        let sema = try #require(ctx.sema)
        let members = try objectLiteralFunctions(ctx)
        let overloads = members.filter { ctx.interner.resolve($0.name) == "get" }
        #expect(overloads.count == 2)
        for overload in overloads {
            let signature = try #require(sema.symbols.functionSignature(for: overload.id))
            #expect(overload.flags.contains(.operatorFunction) == (signature.parameterTypes.count == 1))
        }
        let contains = try #require(members.first { ctx.interner.resolve($0.name) == "contains" })
        #expect(!contains.flags.contains(.operatorFunction))
        let unaryMinus = try #require(members.first { ctx.interner.resolve($0.name) == "unaryMinus" })
        #expect(unaryMinus.flags.contains(.operatorFunction))
    }

    @Test
    func operatorLookupTerminatesOnCyclesAndReadsEachNewGraph() throws {
        let ctx = try semaContext(from: """
        interface Root { operator fun get(index: Int): Int }
        interface Left
        interface Right
        """, includeStdlib: false)
        let symbols = try #require(ctx.sema).symbols
        let root = try #require(symbols.lookupNominal(fqName: [ctx.interner.intern("Root")]))
        let left = try #require(symbols.lookupNominal(fqName: [ctx.interner.intern("Left")]))
        let right = try #require(symbols.lookupNominal(fqName: [ctx.interner.intern("Right")]))
        let name = ctx.interner.intern("get")
        func inherits(_ arity: Int) -> Bool? {
            LeanParser.objectLiteralInheritsOperator(
                name: name, parameterCount: arity, owner: left, symbols: symbols
            )
        }

        symbols.setDirectSupertypes([right], for: left)
        symbols.setDirectSupertypes([left], for: right)
        #expect(inherits(1) == false)
        symbols.setDirectSupertypes([root, left], for: right)
        #expect(inherits(1) == true)
        #expect(inherits(2) == false)
        symbols.setDirectSupertypes([], for: left)
        #expect(inherits(1) == false)
    }

    private func objectLiteralFunctions(_ ctx: CompilationContext) throws -> [SemanticSymbol] {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var functions: [SemanticSymbol] = []
        for expression in ast.arena.exprs {
            guard case let .objectLiteral(_, declID?, _) = expression,
                  case let .objectDecl(objectDecl)? = ast.arena.decl(declID),
                  ctx.sourceManager.origin(of: objectDecl.range.start.file) == .user
            else { continue }
            for declID in objectDecl.memberFunctions {
                let id = try #require(sema.bindings.declSymbol(for: declID))
                functions.append(try #require(sema.symbols.symbol(id)))
            }
        }
        return functions
    }
}

@Suite
struct ObjectLiteralOverrideValidationTests {
    @Test
    func rejectsOverrideOfNonexistentMember() throws {
        let diagnostics = try semaDiagnosticsFromVirtualSource("""
        open class A { open var x: Any = 1 }
        val o = object : A() { override var y: String = "s" }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-NOTHING", in: diagnostics)
    }

    @Test
    func rejectsOverrideOfNonexistentFunction() throws {
        let diagnostics = try semaDiagnosticsFromVirtualSource("""
        open class A { open fun f() = 1 }
        val o = object : A() { override fun g() = 2 }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-NOTHING", in: diagnostics)
    }

    @Test
    func rejectsValOverridingVar() throws {
        let diagnostics = try semaDiagnosticsFromVirtualSource("""
        open class A { open var x: Any = 1 }
        val o = object : A() { override val x: Any = 1 }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-MUTABILITY", in: diagnostics)
    }

    @Test
    func rejectsVarTypeMismatch() throws {
        let diagnostics = try semaDiagnosticsFromVirtualSource("""
        open class A { open var x: Any = 1 }
        val o = object : A() { override var x: String = "s" }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func rejectsMemberHidingInheritedMember() throws {
        let diagnostics = try semaDiagnosticsFromVirtualSource("""
        open class A { open var x: Any = 1 }
        val o = object : A() { var x: Any = 1 }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: diagnostics)
    }

    @Test
    func acceptsValidOverrides() throws {
        let diagnostics = try semaDiagnosticsFromVirtualSource("""
        open class A {
            open var x: Any = 1
            open fun f(): Any = 1
        }
        val o = object : A() {
            override var x: Any = 2
            override fun f(): String = "s"
        }
        """)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-NOTHING", in: diagnostics)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-MUTABILITY", in: diagnostics)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func rejectsOverrideInsideNestedObjectLiteral() throws {
        let diagnostics = try semaDiagnosticsFromVirtualSource("""
        open class A { open var x: Any = 1 }
        val outer = object {
            val inner = object : A() { override var y: String = "s" }
        }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-NOTHING", in: diagnostics)
    }

    @Test
    func rejectsOverrideInsideLocalObjectLiteral() throws {
        let diagnostics = try semaDiagnosticsFromVirtualSource("""
        open class A { open var x: Any = 1 }
        fun make() = object : A() { override var y: String = "s" }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-NOTHING", in: diagnostics)
    }

    // Local classes declared inside function bodies bind through
    // `.localNominalDecl` expressions, which the OFO walk also missed.

    @Test
    func rejectsOverrideOfNonexistentMemberInLocalClass() throws {
        let diagnostics = try semaDiagnosticsFromVirtualSource("""
        open class A { open var x: Any = 1 }
        fun f() { class L : A() { override var y: String = "s" } }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-NOTHING", in: diagnostics)
    }

    @Test
    func rejectsVarTypeMismatchInLocalClass() throws {
        let diagnostics = try semaDiagnosticsFromVirtualSource("""
        open class A { open var x: Any = 1 }
        fun f() { class L : A() { override var x: String = "s" } }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func rejectsValOverridingVarInLocalClass() throws {
        let diagnostics = try semaDiagnosticsFromVirtualSource("""
        open class A { open var x: Any = 1 }
        fun f() { class L : A() { override val x: Any = 1 } }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-MUTABILITY", in: diagnostics)
    }

    @Test
    func rejectsMemberHidingInheritedMemberInLocalClass() throws {
        let diagnostics = try semaDiagnosticsFromVirtualSource("""
        open class A { open var x: Any = 1 }
        fun f() { class L : A() { var x: Any = 1 } }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: diagnostics)
    }

    @Test
    func acceptsValidOverridesInLocalClass() throws {
        let diagnostics = try semaDiagnosticsFromVirtualSource("""
        open class A {
            open var x: Any = 1
            open fun f(): Any = 1
        }
        fun f() {
            class L : A() {
                override var x: Any = 2
                override fun f(): String = "s"
            }
        }
        """)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-NOTHING", in: diagnostics)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-MUTABILITY", in: diagnostics)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func rejectsOverrideInLocalClassNestedInLocalClass() throws {
        let diagnostics = try semaDiagnosticsFromVirtualSource("""
        open class A { open var x: Any = 1 }
        fun f() {
            class Outer {
                class Inner : A() { override var y: String = "s" }
            }
        }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-NOTHING", in: diagnostics)
    }

    // KUU-4300: the object literal's `declBySymbolCache` reverse map was built
    // with `Dictionary(uniqueKeysWithValues:)`, which trapped whenever
    // `bindings.declSymbols` bound two decls to one symbol deduplicated by
    // `SymbolTable.define` (e.g. a repeated `class Dup`). An `override` member
    // without an explicit visibility modifier forces the cache build during
    // implicit-visibility resolution, so the whole sema pass crashed instead
    // of reporting the redeclaration.
    @Test
    func reportsRedeclarationInsteadOfTrappingOnDedupSymbol() throws {
        let diagnostics = try semaDiagnosticsFromVirtualSource("""
        interface I { fun f() }
        class Dup {}
        class Dup {}
        fun make() {
            val o = object : I { override fun f() {} }
        }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-0001", in: diagnostics)
    }

    // Same dedup-symbol trap on the property path: an `override var` with no
    // explicit visibility forces both the implicit setter visibility and the
    // implicit member visibility lookups, each of which builds the reverse
    // declBySymbol map.
    @Test
    func reportsRedeclarationInsteadOfTrappingOnDedupSymbolForProperty() throws {
        let diagnostics = try semaDiagnosticsFromVirtualSource("""
        interface I { var x: Int }
        class Dup {}
        class Dup {}
        fun make() {
            val o = object : I { override var x: Int = 1 }
        }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-0001", in: diagnostics)
    }

    // KUU-4336: the same trap triggered by same-kind *property* redeclarations
    // (`val Symbol` twice binds two decls to one symbol) with the anonymous
    // object literal in a top-level property initializer instead of a function
    // body. kswiftc --emit library used to trap with
    // `Duplicate values for key: 'SymbolID(...)'` instead of reporting
    // SEMA-0001.
    @Test
    func reportsRedeclarationInsteadOfTrappingOnDedupPropertySymbol() throws {
        let diagnostics = try semaDiagnosticsFromVirtualSource("""
        val Symbol = 1
        val Symbol = 2
        interface I { fun f() }
        val o = object : I { override fun f() {} }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-0001", in: diagnostics)
    }
}

/// KUU-4517: an object literal's supertype constructor arguments are checked
/// inside the object's own header scope, where the superclass's companion
/// object is the innermost implicit receiver. An unqualified `this` there
/// binds to the companion — `object : Base(this)` passes `Base.Companion`,
/// not the enclosing extension receiver — and companion members resolve
/// without a qualifier, matching kotlinc's overload choice.
