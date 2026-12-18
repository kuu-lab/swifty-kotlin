#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendListSumOfTests {

    @Test
    func testCodegenListSumOfUsesListRuntime() throws {
        let source = """
        fun main() {
            val values = listOf(1, 2, 3)
            println(values.sumOf { it * 2 })
            println(emptyList<Int>().sumOf { it * 10 })
            println(values.sumOf { it.toLong() })
            println(values.sumOf { it.toDouble() })
            println(emptyList<Int>().sumOf { it.toLong() })
            println(emptyList<Int>().sumOf { it.toDouble() })
        }
        """

        try assertKotlinOutput(source, moduleName: "ListSumOfRuntime", expected: "12\n0\n6\n6.0\n0\n0.0\n")
    }
}

@Suite
struct CodegenBackendListViewConformanceTests {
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
        try assertKotlinOutput(source, moduleName: "ListViewConformance", expected: expected)
        try assertKotlinOutput(
            source,
            moduleName: "ListViewConformanceFromSource",
            expected: expected,
            allowDefaultStdlibLibrary: false
        )
    }
}

@Suite
struct CodegenBackendLocalClassInheritedCaptureTests {
    @Test(arguments: [true, false])
    func inheritedCaptureFieldsAreInitialized(allowDefaultStdlibLibrary: Bool) throws {
        let source = try diffCaseSource("local_class_inherited_capture.kt", file: #filePath)
        if allowDefaultStdlibLibrary { _ = try testStdlibArtifactPath() }
        do {
            let optLevel = TestOptimization.defaultLevel
            try assertKotlinOutput(
                source,
                moduleName: "KUU2272LocalClassInheritedCapture",
                expected: "OK\nOK\nOK\nOK\nbase|derived\nOK\n",
                optLevel: optLevel,
                allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
            )
        }
    }
}
#endif
