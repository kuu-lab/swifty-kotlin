#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendListViewConformanceTests {
    @Test
    func continuationReadsTheDestinationOnlyForCopiesAndStopsAtTheJump() throws {
        let scan = try #require(ListViewCheckContinuationScan(resolve: LeanParser.resolveFeatureSymbol))
        var trace: [ListViewCheckContinuationScan.Kind] = []
        var offsets: [Int] = []
        let length = scan.call(count: 5, thrown: .max) { field, offset in
            trace.append(field)
            offsets.append(offset)
            switch (offset, field) {
            case (0, .primary): return 1
            case (1, .primary): return (UInt64(UInt32.max) << 8) | 2
            case (1, .copyDestination): return 7
            case (2, .primary): return (7 << 8) | 3
            default:
                Issue.record("Unexpected instruction field")
                return 0
            }
        }
        #expect(length == 3)
        #expect(trace == [.primary, .primary, .copyDestination, .primary])
        #expect(offsets == [0, 1, 1, 2])
    }

    @Test
    func continuationUsesTheSliceStartAndOnlyFollowsTheThrownValue() {
        let thrown = KIRExprID(rawValue: -1)
        let copy = KIRExprID(rawValue: 7)
        let other = KIRExprID(rawValue: 8)
        let instructions: [KIRInstruction] = [
            .nop, .copy(from: thrown, to: copy), .jumpIfNotNull(value: copy, target: 1),
            .jumpIfNotNull(value: thrown, target: 2),
        ]
        #expect(LeanParser.listViewCheckContinuationLength(instructions[1...], thrown: thrown) == 2)
        #expect(LeanParser.listViewCheckContinuationLength(instructions[1...], thrown: other) == 0)
        #expect(LeanParser.listViewCheckContinuationLength(instructions[...], thrown: thrown) == 0)
        #expect(LeanParser.listViewCheckContinuationLength(instructions[1 ..< 1], thrown: thrown) == 0)
        #expect(LeanParser.listViewCheckContinuationLength(instructions[1 ..< 2], thrown: thrown) == 0)
    }

    @Test
    func listViewTypesMatchKotlinJVM() throws {
        let source = """
        // KUU-1312: Check both inferred and erased view types.
        fun checkView(value: Any) {
            println(value is MutableList<*>)
            println(value is RandomAccess)
            println(value is List<*>)
            println(value is Collection<*>)
            println(value is Iterable<*>)
            println(value is ArrayList<*>)
        }

        fun main() {
            val list = mutableListOf(1, 2, 3, 4)
            val sub = list.subList(1, 3)
            println(sub is MutableList<*>)
            println(sub is RandomAccess)
            checkView(sub)
            checkView(sub.subList(0, 1))
            sub[0] = 20
            ((sub as Any) as MutableList<Int>).add(30)
            println(list)
            val reversed = list.asReversed()
            println(reversed is MutableList<*>)
            println(reversed is RandomAccess)
            checkView(reversed)
            checkView(reversed.subList(0, 1))
            val mutableReversed = (reversed as Any) as MutableList<Int>
            mutableReversed[0] = 40
            reversed.add(0, 50)
            println(list)
            val readOnly: List<Int> = list
            checkView(readOnly.asReversed())
            checkView(readOnly.subList(0, 1))
            val deque = ArrayDeque<Int>()
            deque.add(1)
            deque.add(2)
            checkView(deque.subList(0, 1))
            checkView(deque.asReversed())
        }
        """
        let expected = "true\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\nfalse\ntrue\ntrue\ntrue\ntrue\ntrue\nfalse\n[1, 20, 3, 30, 4]\ntrue\nfalse\ntrue\nfalse\ntrue\ntrue\ntrue\nfalse\ntrue\nfalse\ntrue\ntrue\ntrue\nfalse\n[1, 20, 3, 30, 40, 50]\nfalse\nfalse\ntrue\ntrue\ntrue\nfalse\ntrue\ntrue\ntrue\ntrue\ntrue\nfalse\ntrue\nfalse\ntrue\ntrue\ntrue\nfalse\ntrue\nfalse\ntrue\ntrue\ntrue\nfalse\n"
        try assertKotlinOutput(
            source,
            moduleName: "ListViewConformanceFromSource",
            expected: expected
        )
    }
}

@Suite
struct CodegenBackendLocalClassInheritedCaptureTests {
    // Cached-stdlib execution is covered by the Native artifact lane in classes_delegation.kt.
    @Test
    func inheritedCaptureFieldsAreInitialized() throws {
        let source = try diffCaseSource("local_class_inherited_capture.kt", file: #filePath)
        for optLevel in [OptimizationLevel.O0, .O2] {
            try assertKotlinOutput(
                source,
                moduleName: "KUU2272LocalClassInheritedCapture",
                expected: "OK\nOK\nOK\nOK\nbase|derived\nOK\n",
                optLevel: optLevel,
                allowDefaultStdlibLibrary: false
            )
        }
    }
}
#endif
