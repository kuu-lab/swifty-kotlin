import Foundation
import RuntimeABI
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct CheckedSortedBoundCallTests {
    @Test
    func sourceDeclaredRuntimeCallsCarryAndRethrowABIChannel() throws {
        let path = "checked-runtime-probe.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data("""
        import kotlin.internal.CheckedSet
        import kotlin.internal.CheckedMap
        fun main() {}
        fun probe(set: CheckedSet, map: CheckedMap) {
            set.headSet(2); set.tailSet(1); set.subSet(1, 2)
            map.headMap(2); map.tailMap(1); map.subMap(1, 2)
            set.lower(1); set.floor(1); set.ceiling(1); set.higher(1)
            map.lowerKey(1); map.floorKey(1); map.ceilingKey(1); map.higherKey(1)
            set.first(); set.last(); set.pollFirst(); set.pollLast(); set.descendingIterator(); map.firstKey(); map.lastKey(); map.firstEntry(); map.lastEntry(); map.pollFirstEntry(); map.pollLastEntry()
        }
        """.utf8))
        _ = manager.addFile(path: "__bundled_kotlin/CheckedRuntimeProbe.kt", contents: Data("""
        package kotlin.internal
        interface CheckedSet {
            @KsSymbolName("__kk_sorted_set_head_set")
            fun headSet(e: Int): CheckedSet
            @KsSymbolName("__kk_sorted_set_tail_set")
            fun tailSet(e: Int): CheckedSet
            @KsSymbolName("__kk_sorted_set_sub_set")
            fun subSet(from: Int, to: Int): CheckedSet
            @KsSymbolName("__kk_sorted_set_lower")
            fun lower(e: Int): Int?
            @KsSymbolName("__kk_sorted_set_floor")
            fun floor(e: Int): Int?
            @KsSymbolName("__kk_sorted_set_ceiling")
            fun ceiling(e: Int): Int?
            @KsSymbolName("__kk_sorted_set_higher")
            fun higher(e: Int): Int?
            @KsSymbolName("__kk_sorted_set_first")
            fun first(): Int
            @KsSymbolName("__kk_sorted_set_last")
            fun last(): Int
            @KsSymbolName("__kk_sorted_set_poll_first")
            fun pollFirst(): Int?
            @KsSymbolName("__kk_sorted_set_poll_last")
            fun pollLast(): Int?
            @KsSymbolName("__kk_sorted_set_descending_iterator")
            fun descendingIterator(): Any?
        }
        interface CheckedMap {
            @KsSymbolName("__kk_sorted_map_head_map")
            fun headMap(k: Int): CheckedMap
            @KsSymbolName("__kk_sorted_map_tail_map")
            fun tailMap(k: Int): CheckedMap
            @KsSymbolName("__kk_sorted_map_sub_map")
            fun subMap(from: Int, to: Int): CheckedMap
            @KsSymbolName("__kk_sorted_map_lower_key")
            fun lowerKey(key: Int): Int?
            @KsSymbolName("__kk_sorted_map_floor_key")
            fun floorKey(key: Int): Int?
            @KsSymbolName("__kk_sorted_map_ceiling_key")
            fun ceilingKey(key: Int): Int?
            @KsSymbolName("__kk_sorted_map_higher_key")
            fun higherKey(key: Int): Int?
            @KsSymbolName("__kk_sorted_map_first_key")
            fun firstKey(): Int
            @KsSymbolName("__kk_sorted_map_last_key")
            fun lastKey(): Int
            @KsSymbolName("__kk_sorted_map_first_entry")
            fun firstEntry(): Any?
            @KsSymbolName("__kk_sorted_map_last_entry")
            fun lastEntry(): Any?
            @KsSymbolName("__kk_sorted_map_poll_first_entry")
            fun pollFirstEntry(): Any?
            @KsSymbolName("__kk_sorted_map_poll_last_entry")
            fun pollLastEntry(): Any?
        }
        """.utf8), origin: .bundledStdlib)
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "CheckedSortedBoundCallTests", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runSema(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        try BuildKIRPhase().run(context)
        let module = try #require(context.kir)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
        let expected: Set<String> = [
            "__kk_sorted_set_head_set",
            "__kk_sorted_set_tail_set",
            "__kk_sorted_set_sub_set",
            "__kk_sorted_map_head_map",
            "__kk_sorted_map_tail_map",
            "__kk_sorted_map_sub_map",
            "__kk_sorted_set_lower",
            "__kk_sorted_set_floor",
            "__kk_sorted_set_ceiling",
            "__kk_sorted_set_higher",
            "__kk_sorted_map_lower_key",
            "__kk_sorted_map_floor_key",
            "__kk_sorted_map_ceiling_key",
            "__kk_sorted_map_higher_key",
            "__kk_sorted_set_first",
            "__kk_sorted_set_last",
            "__kk_sorted_set_poll_first",
            "__kk_sorted_set_poll_last",
            "__kk_sorted_set_descending_iterator",
            "__kk_sorted_map_first_key",
            "__kk_sorted_map_last_key",
            "__kk_sorted_map_first_entry",
            "__kk_sorted_map_last_entry",
            "__kk_sorted_map_poll_first_entry",
            "__kk_sorted_map_poll_last_entry",
        ]
        for name in expected {
            let spec = try #require(RuntimeABISpec.byName[name])
            #expect(spec.isThrowing)
            #expect(spec.parameters.last?.isThrownResult == true)
        }
        var seen: Set<String> = []
        var slots: Set<KIRExprID> = []
        for instruction in body {
            guard case let .call(_, callee, _, _, canThrow, thrownResult, _, _) = instruction else { continue }
            let name = context.interner.resolve(callee)
            guard expected.contains(name) else { continue }
            seen.insert(name)
            #expect(canThrow)
            slots.insert(try #require(thrownResult))
        }
        #expect(seen == expected)
        let rethrownSlots = Set(body.compactMap { instruction -> KIRExprID? in
            guard case let .rethrow(value) = instruction else { return nil }
            return value
        })
        #expect(slots.isSubset(of: rethrownSlots))
    }
}
