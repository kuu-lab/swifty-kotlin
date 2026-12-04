#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension CompilerPluginNoArgTests {
    @Test
    func testLeanSuperConstructorPlan() {
        let candidates = [
            (arity: 2, defaultFlags: [true, true]),
            (arity: 1, defaultFlags: []),
            (arity: 1, defaultFlags: [false]),
            (arity: 1, defaultFlags: [true, false]),
            (arity: 1, defaultFlags: [true]),
        ]
        #expect(LeanParser.noArgSuperConstructor(candidates: candidates, isEnum: false) == .delegate(3))
        #expect(LeanParser.noArgSuperConstructor(candidates: candidates + [(0, [])], isEnum: true) == .delegate(5))
        let inapplicable = Array(candidates[1 ... 2])
        #expect(LeanParser.noArgSuperConstructor(candidates: inapplicable, isEnum: true) == .implicitEnumSuper)
        #expect(LeanParser.noArgSuperConstructor(candidates: inapplicable, isEnum: false) == .missingSuper)
    }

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
#endif
