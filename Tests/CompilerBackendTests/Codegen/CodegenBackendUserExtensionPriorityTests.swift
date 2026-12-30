#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendUserExtensionPriorityTests {
    private static let functions: [(name: String, parameters: String, lambda: String, type: String)] = [
        ("any", "(p: (E) -> Boolean)", "{ true }", "(E) -> Boolean"),
        ("all", "(p: (E) -> Boolean)", "{ true }", "(E) -> Boolean"),
        ("none", "(p: (E) -> Boolean)", "{ true }", "(E) -> Boolean"),
        ("count", "(p: (E) -> Boolean)", "{ true }", "(E) -> Boolean"),
        ("forEach", "(p: (E) -> Unit)", "{ }", "(E) -> Unit"),
        ("map", "(p: (E) -> Int)", "{ 1 }", "(E) -> Int"),
        ("filter", "(p: (E) -> Boolean)", "{ true }", "(E) -> Boolean"),
        ("first", "(p: (E) -> Boolean)", "{ true }", "(E) -> Boolean"),
        ("find", "(p: (E) -> Boolean)", "{ true }", "(E) -> Boolean"),
        ("maxBy", "(p: (E) -> Int)", "{ 1 }", "(E) -> Int"),
        ("minByOrNull", "(p: (E) -> Int)", "{ 1 }", "(E) -> Int"),
        ("maxOf", "(p: (E) -> Int)", "{ 1 }", "(E) -> Int"),
        ("sumBy", "(p: (E) -> Int)", "{ 1 }", "(E) -> Int"),
        ("sumOf", "(p: (E) -> Int)", "{ 1 }", "(E) -> Int"),
        ("associateBy", "(p: (E) -> Int)", "{ 1 }", "(E) -> Int"),
        ("groupBy", "(p: (E) -> Int)", "{ 1 }", "(E) -> Int"),
        ("joinToString", "(p: (E) -> CharSequence)", "{ \"x\" }", "(E) -> CharSequence"),
    ]

    private static let receivers: [(type: String, value: String)] = [
        ("List<Int>", "listOf(1, 2)"),
        ("MutableList<Int>", "mutableListOf(1, 2)"),
        ("Set<Int>", "setOf(1, 2)"),
        ("MutableSet<Int>", "mutableSetOf(1, 2)"),
        ("Collection<Int>", "listOf(1, 2)"),
        ("MutableCollection<Int>", "mutableListOf(1, 2)"),
        ("Iterable<Int>", "listOf(1, 2)"),
        ("Sequence<Int>", "sequenceOf(1, 2)"),
    ]

    @Test
    func userExtensionWinsOverStdlibCollectionFunctions() throws {
        var probes: [String] = []
        for receiver in Self.receivers {
            for function in Self.functions where function.name != "forEach" || receiver.type == "Sequence<Int>" {
                let parameters = function.parameters.replacingOccurrences(of: "E)", with: "Int)")
                let type = function.type.replacingOccurrences(of: "E)", with: "Int)")
                probes.append("""
                fun probe\(probes.count)() {
                    fun \(receiver.type).\(function.name)\(parameters): String = "own"
                    val r: \(receiver.type) = \(receiver.value)
                    val g: \(type) = \(function.lambda)
                    val a: Any? = r.\(function.name)(g)
                    val b: Any? = r.\(function.name) \(function.lambda)
                    if (a != "own" || b != "own") println("\(receiver.type) \(function.name): value=${a == "own"} lambda=${b == "own"}")
                }
                """)
            }
        }
        for name in ["count", "sumOf"] {
            let result = name == "count" ? "Boolean" : "Int"
            let lambda = name == "count" ? "{ true }" : "{ 1 }"
            probes.append("""
            fun probe\(probes.count)() {
                fun <T> List<T>.\(name)(p: (T) -> \(result)): String = "own"
                val r: List<Int> = listOf(1, 2)
                val x: Any? = r.\(name) \(lambda)
                if (x != "own") println("generic \(name)")
            }
            """)
        }
        let calls = probes.indices.map { "    probe\($0)()" }.joined(separator: "\n")
        let source = probes.joined(separator: "\n") + """

        fun unrelated() {
            fun List<String>.count(p: (String) -> Boolean): String = "own"
            fun List<String>.sumOf(p: (String) -> Int): String = "own"
            val r = listOf(1, 2)
            println("unrelated " + r.count { it > 0 } + " " + r.sumOf { it })
        }

        fun wrongArity() {
            fun List<Int>.count(extra: Int, p: (Int) -> Boolean): String = "own"
            fun List<Int>.sumOf(extra: Int, p: (Int) -> Int): String = "own"
            fun List<Int>.map(extra: Int, p: (Int) -> Int): String = "own"
            val r = listOf(1, 2)
            println("arity " + r.count { it > 0 } + " " + r.sumOf { it } + " " + r.map { it })
        }

        fun wrongLambdaResult() {
            fun List<Int>.count(p: (Int) -> String): String = "own"
            fun List<Int>.sumOf(p: (Int) -> String): String = "own"
            val r = listOf(1, 2)
            val p: (Int) -> Boolean = { it > 0 }
            val f: (Int) -> Int = { it }
            println("result " + r.count(p) + " " + r.sumOf(f))
        }

        fun otherShape() {
            fun Sequence<Int>.map(p: (Int, Int) -> Int): String = "own"
            val r: Sequence<Int> = sequenceOf(1, 2)
            println("shape " + r.map { index, value -> index + value } + " " + r.map { it }.toList())
        }

        class OwnSequence : Sequence<Int> {
            override fun iterator(): Iterator<Int> = listOf(1, 2).iterator()
            fun map(p: (Int) -> Int): String = "own"
        }

        fun ownMember() {
            val own = OwnSequence()
            val erased: Sequence<Int> = own
            println("member " + own.map { it } + " " + erased.map { it }.toList())
        }

        fun main() {
        \(calls)
            unrelated()
            wrongArity()
            wrongLambdaResult()
            otherShape()
            ownMember()
        }
        """

        let output = try runKotlinOutput(source, moduleName: "Bug27095UserExtensionPriority")
        #expect(output == "unrelated 2 3\narity 2 3 [1, 2]\nresult 2 3\nshape own [1, 2]\nmember own [1, 2]\n", "stdout: \(output)")
    }

    private func runKotlinOutput(_ source: String, moduleName: String) throws -> String {
        var output = ""
        try withTemporaryFile(contents: source) { path in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            defer { removeTestExecutable(atPath: outputBase) }
            let ctx = try runCodegenPipeline(
                inputPath: path,
                moduleName: moduleName,
                emit: .executable,
                outputPath: outputBase
            )
            try LinkPhase().run(ctx)
            let result = try CommandRunner.run(executable: outputBase, arguments: [])
            output = result.stdout.replacingOccurrences(of: "\r\n", with: "\n")
        }
        return output
    }
}
#endif
