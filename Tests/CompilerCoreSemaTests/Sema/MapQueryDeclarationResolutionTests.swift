@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapContainsValueOverloadResolutionTests {
    private static let declaration = """
    package kotlin.collections
    interface Map<K, out V> {
        fun containsValue(value: @UnsafeVariance V): Boolean
    }
    """

    @Test
    func doesNotIgnoreAnUndeclaredContainsValueLabel() throws {
        _ = try semaContext(from: [Self.declaration, """
        fun check(map: Map<Int, String>, word: String): Boolean = map.containsValue(wrong = word)
        """], expecting: [.error(atLeast: true)])
    }

    @Test
    func preservesNullableValuesAndConcreteOverrides() throws {
        let ctx = try semaContext(from: [Self.declaration, """
        class UserMap : Map<Int, String?> {
            override fun containsValue(value: String?): Boolean = value == null
        }
        fun callInterface(map: Map<Int, String?>): Boolean = map.containsValue(value = null)
        fun callConcrete(map: UserMap): Boolean = map.containsValue(value = null)
        """])
        let sema = try #require(ctx.sema)
        for components in [["kotlin", "collections", "Map", "containsValue"], ["UserMap", "containsValue"]] {
            let callee = try #require(sema.symbols.lookup(fqName: components.map(ctx.interner.intern)))
            #expect(sema.bindings.callBindings.values.contains {
                $0.chosenCallee == callee && $0.parameterMapping == [0: 0]
            })
        }
    }

    @Test
    func doesNotInventContainsValueWithoutADeclaration() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            interface Map<K, out V>
            """,
            """
            fun check(input: Map<Int, String?>) { input.containsValue(value = null) }
            """,
        ], expecting: [.error(count: 1)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }

    @Test
    func preservesTheDeclaredValueTypeOnProjectedAndNullableReceivers() throws {
        let ctx = try semaContext(from: [Self.declaration, """
        fun checked(input: Map<Int, out Number?>, optional: Map<Int, Number?>?) {
            val present: Boolean = input.containsValue(value = 7)
            val absent: Boolean? = optional?.containsValue(value = null)
        }
        """])
        let sema = try #require(ctx.sema)
        let member = try #require(sema.symbols.lookup(
            fqName: ["kotlin", "collections", "Map", "containsValue"].map(ctx.interner.intern)
        ))
        #expect(sema.bindings.callBindings.values.count {
            $0.chosenCallee == member && $0.parameterMapping == [0: 0]
        } == 2)
    }
}

@Suite
struct MapCountDeclarationTests {
    @Test
    func projectedMapUsesTheDeclaredCountOverloads() throws {
        let ctx = try semaContext(from: """
            fun probe(input: Map<out Number, String?>) {
                val total: Int = input.count()
                val filtered: Int = input.count(predicate = { it.value != null })
            }
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "count", in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
        #expect(calls.count == 2)
        var arities: Set<Int> = []
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "count"])
            #expect(binding.substitutedTypeArguments.count == 2)
            arities.insert(binding.parameterMapping.count)
        }
        #expect(arities == Set([0, 1]))
    }

    @Test
    func rejectsUnknownLabelAndNonBooleanPredicate() throws {
        let ctx = try semaContext(from: """
            fun probe(input: Map<Int, String>) {
                input.count(condition = { true })
                input.count(predicate = { it.value.length })
            }
            """, expecting: [.error(count: 2)], includeStdlib: true)
        #expect(ctx.errorDiagnostics.count == 2)
    }

    @Test
    func mapWithoutDeclaredCountIsRejected() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            interface Map<K, out V>
            """,
            """
            fun absent(values: Map<Int, String>) { values.count() }
            """,
        ], expecting: [.error(count: 1)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }

}

@Suite
struct MapContainsDeclarationTests {
    @Test
    func projectedAndNullableMapContainsUsesItsNamedParameter() throws {
        let ctx = try semaContext(from: """
            fun projected(input: Map<out Number, String?>): Boolean = input.contains(key = 2)
            fun nullable(input: Map<Number?, String?>?): Boolean? = input?.contains(key = null)
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            switch expr {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ctx.interner.resolve(name) == "contains"
            default:
                return false
            }
        }
        #expect(calls.count == 2)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "contains"])
            #expect(binding.parameterMapping == [0: 0])
            #expect(binding.substitutedTypeArguments.count == 2)
        }
    }

    @Test
    func rejectsIncorrectKeyTypeAndLabel() throws {
        let ctx = try semaContext(from: """
            fun invalid(input: Map<Int, String>) {
                input.contains(key = "wrong")
                input.contains(value = 2)
            }
            """, expecting: [.error(count: 2)], includeStdlib: true)
        #expect(ctx.errorDiagnostics.count == 2)
    }

    @Test
    func mapDoesNotInventContainsWithoutItsExtension() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            interface Map<K, out V>
            """,
            """
            fun check(input: Map<Int, String>) {
                input.contains(2)
            }
            """,
        ], expecting: [.error(count: 1)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }
}

@Suite
struct MapContainsKeyDeclarationTests {
    @Test
    func mapsPreserveNamedKeyAndNullableReceiver() throws {
        let ctx = try semaContext(from: """
            fun check(input: Map<Number, String?>, optional: Map<Number, String?>?) {
                val a: Boolean = input.containsKey(key = 7)
                val b: Boolean? = optional?.containsKey(key = 7)
            }
            """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            switch expr {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ctx.interner.resolve(name) == "containsKey"
            default:
                return false
            }
        }
        #expect(calls.count == 2)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "Map", "containsKey"])
            #expect(binding.substitutedTypeArguments.count == 2)
        }
    }

    @Test
    func mapDoesNotInventContainsKeyWithoutADeclaration() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            interface Map<K, out V>
            """,
            """
            fun check(input: Map<Int, String>) { input.containsKey(key = 7) }
            """,
        ], expecting: [.error(count: 1)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }
}
