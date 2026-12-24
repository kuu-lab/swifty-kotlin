@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct MemberCandidateSelectionTests {}

#if canImport(Testing)
extension MemberCandidateSelectionTests {
    @Test
    func userDefinedMutableMapWithDefaultIsSelected() throws {
        let ctx = try semaContext(from: """
        package kotlin.collections
        interface Map<K, V>
        interface MutableMap<K, V> : Map<K, V>
        fun <K, V> Map<K, V>.withDefault(defaultValue: (K) -> V): Map<K, V> = this
        fun <K, V> MutableMap<K, V>.withDefault(defaultValue: (K) -> V): MutableMap<K, V> = this
        fun probe(map: MutableMap<String, Int>): MutableMap<String, Int> = map.withDefault { 0 }
        """, expecting: [], includeStdlib: false)
        let receiver = try selectedReceiverName("withDefault", in: ctx)
        #expect(receiver == "MutableMap")
        let binding = try selectedBinding("withDefault", in: ctx)
        let sema = try #require(ctx.sema)
        #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
    }

    @Test
    func mutableReceiverKeepsMapCandidateWhenNoMutableCandidateExists() throws {
        let ctx = try semaContext(from: """
        package kotlin.collections
        interface Map<K, V>
        interface MutableMap<K, V> : Map<K, V>
        fun <K, V> Map<K, V>.withDefault(defaultValue: (K) -> V): Map<K, V> = this
        fun probe(map: MutableMap<String, Int>): Map<String, Int> = map.withDefault { 0 }
        """, expecting: [], includeStdlib: false)
        #expect(try selectedReceiverName("withDefault", in: ctx) == "Map")
    }

    @Test
    func floatingRangeCoerceInSelectsUserExtensionWithoutRepeatingCandidate() throws {
        let ctx = try semaContext(from: """
        import kotlin.ranges.ClosedFloatingPointRange
        class UserBox<T>(val value: T)
        fun <T : Comparable<T>> UserBox<T>.coerceIn(range: ClosedFloatingPointRange<T>): UserBox<T> = this
        fun floatProbe(box: UserBox<Double>): UserBox<Double> = box.coerceIn(1.0..3.0)
        """, includeStdlib: true)
        let binding = try selectedBinding("coerceIn", in: ctx)
        let sema = try #require(ctx.sema)
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        let receiver = try #require(signature.receiverType)
        let (_, receiverSymbol) = try #require(resolveClassTypeSymbol(receiver, sema: sema))
        #expect(receiverSymbol.name == ctx.interner.intern("UserBox"))
        #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
    }

    @Test
    func nonFloatingArgumentRemovesFloatingRangeOverload() throws {
        let ctx = try semaContext(from: """
        import kotlin.ranges.ClosedFloatingPointRange
        class UserBox<T>(val value: T)
        fun <T : Comparable<T>> UserBox<T>.coerceIn(range: ClosedFloatingPointRange<T>): UserBox<T> = this
        fun <T> UserBox<T>.coerceIn(limit: Int): UserBox<T> = this
        fun probe(box: UserBox<Double>): UserBox<Double> = box.coerceIn(2)
        """, includeStdlib: true)
        let binding = try selectedBinding("coerceIn", in: ctx)
        let sema = try #require(ctx.sema)
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        #expect(signature.parameterTypes == [sema.types.intType])
    }

    private func selectedBinding(_ name: String, in ctx: CompilationContext) throws -> CallBinding {
        let ast = try #require(ctx.ast)
        let callID = try #require(firstExprID(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .memberCall(_, callee, _, _, _) = expr else { return false }
            return ctx.interner.resolve(callee) == name
        })
        return try #require(ctx.sema?.bindings.callBinding(for: callID))
    }

    private func selectedReceiverName(_ name: String, in ctx: CompilationContext) throws -> String {
        let sema = try #require(ctx.sema)
        let binding = try selectedBinding(name, in: ctx)
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        let receiver = try #require(signature.receiverType)
        let (_, receiverSymbol) = try #require(resolveClassTypeSymbol(receiver, sema: sema))
        return ctx.interner.resolve(receiverSymbol.name)
    }
}
#endif

extension MemberCandidateSelectionTests {
    private var owner: UInt64 { 42 }

    @Test
    func noStdlibEnumValuesBindsThroughProductionSema() throws {
        let source = """
        enum class Direction { NORTH, SOUTH }
        fun probe() = Direction.values()
        """
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let context = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = context.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(context)
        #expect(!context.diagnostics.hasError, "Unexpected diagnostics: \(context.diagnostics.diagnostics)")

        let sema = try #require(context.sema)
        let directionName = context.interner.intern("Direction")
        let valuesName = context.interner.intern("values")
        let owner = try #require(sema.symbols.lookup(fqName: [directionName]))
        let valuesSymbol = try #require(sema.symbols.lookupAll(fqName: [directionName, valuesName]).first {
            sema.symbols.parentSymbol(for: $0) == owner
        })
        #expect(sema.symbols.functionSignature(for: valuesSymbol)?.receiverType == nil)
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == valuesSymbol })
    }
}
