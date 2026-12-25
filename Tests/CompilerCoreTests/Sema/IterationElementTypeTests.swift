#if canImport(Testing)
@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

/// A for-loop over a Map subtype always took Map.Entry<K, V> as its element
/// type, even when Sema selected a user-declared iterator() operator whose
/// next() returns something else. Only the stdlib Map iterator yields entries.
@Suite
struct MapUserIteratorLoopElementTypeTests {
    @Test
    func userIteratorOnMapSubtypeDecidesLoopElementType() throws {
        _ = try semaContext(from: """
            class Tags(private val backing: Map<String, Int>) : Map<String, Int> by backing {
                operator fun iterator(): Iterator<String> = backing.keys.iterator()
            }

            fun use(tags: Tags): Int {
                var total = 0
                for (tag in tags) {
                    val name: String = tag
                    total += name.length
                }
                return total
            }
            """, includeStdlib: true)
    }

    @Test
    func stdlibMapIteratorStillYieldsEntries() throws {
        _ = try semaContext(from: """
            fun use(values: Map<String, Int>): Int {
                var total = 0
                for (entry in values) {
                    val key: String = entry.key
                    total += key.length + entry.value
                }
                for ((key, value) in values) total += key.length + value
                return total
            }
            """, includeStdlib: true)
    }
}

@Suite
struct SequenceBuilderExtensionElementTypesTests {
    @Test
    func sequenceBuilderSelectsElementTypesFromTheMatchingScope() throws {
        let ctx = try semaContext(
            from: """
                fun SequenceScope<String>.emitString() {}

                fun implicitBuilder() = sequence { emitString() }
                fun explicitBuilder() = sequence { this.emitString() }
                fun nestedLambdaBuilder() = sequence {
                    listOf(1).forEach { emitString() }
                }

                object ExtensionHost {
                    fun SequenceScope<String>.emitFromMemberExtension() {}
                }
                fun memberExtensionBuilder() = sequence {
                    with(ExtensionHost) { emitFromMemberExtension() }
                }

                fun nestedSequenceBuilder() = sequence {
                    sequence<String> { emitString() }
                    yield(1)
                }

                """,
            includeStdlib: true
        )

        try expectElementType("implicitBuilder", equals: "String", in: ctx)
        try expectElementType("explicitBuilder", equals: "String", in: ctx)
        try expectElementType("nestedLambdaBuilder", equals: "String", in: ctx)
        try expectElementType("memberExtensionBuilder", equals: "String", in: ctx)
        try expectElementType("nestedSequenceBuilder", equals: "Int", in: ctx)
    }

    @Test(arguments: ["starProjectionCall()", "ordinaryCall()"])
    func sequenceBuilderRequiresAnElementTypeConstraint(_ body: String) throws {
        let ctx = try semaContext(
            from: """
                fun SequenceScope<*>.starProjectionCall() {}
                fun ordinaryCall() {}
                fun result() = sequence { \(body) }
                """,
            expecting: [.error(atLeast: true)],
            includeStdlib: true
        )
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.message.lowercased().contains("infer")
        })
    }

    private func expectElementType(
        _ functionName: String,
        equals expectedType: String,
        in context: CompilationContext
    ) throws {
        let sema = try #require(context.sema)
        let function = try #require(sema.symbols.lookup(fqName: [context.interner.intern(functionName)]))
        let signature = try #require(sema.symbols.functionSignature(for: function))
        guard case let .classType(resultType) = sema.types.kind(of: signature.returnType) else {
            Issue.record("Expected a class result for \(functionName)")
            return
        }
        let sequence = try #require(sema.symbols.lookup(fqName: [
            "kotlin", "sequences", "Sequence",
        ].map(context.interner.intern)))
        #expect(resultType.classSymbol == sequence)
        #expect(sema.types.nominalTypeParameterVariances(for: resultType.classSymbol) == [.out])
        guard case let .invariant(elementType)? = resultType.args.first else {
            Issue.record("Expected the declared Sequence<T> result for \(functionName)")
            return
        }
        #expect(sema.types.renderType(elementType) == expectedType)
    }
}
#endif
