#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: ["listOf(1, 2, 3)", "intArrayOf(1, 2, 3)", "\"abc\""])
    func stdlibLoopsDiscardMixedBranchValues(iterable: String) throws {
        try withWorkspace { root in
            let library = try m22Build(root: root, name: "kswiftk-stdlib.jar", stdlib: true)
            try #require(library.1 == 0, "\(library.2.map(\.message))")
            let output = try m22Build(root: root, sources: [("Main.kt", """
            fun Any.firstItem(): Any? = if (this is List<*>) this[0] else null
            fun Iterable<*>.firstIfList(): Any? = if (this is List<*>) this[0] else null
            fun main() {
                var skip = 1
                val result = mutableListOf<Any?>()
                for (element in \(iterable)) {
                    if (skip == 0) result.add(element) else skip--
                }
                println(result)
                println((listOf(4, 5) as Any).firstItem())
                println(listOf(6, 7).firstIfList())
            }
            """)], name: "loops.jar", classpath: [library.0.path])
            try #require(output.1 == 0, "\(output.2.map(\.message))")
            let execution = try java(["-cp", output.0.path + ":" + library.0.path, "MainKt"])
            #expect(execution.stdout == (iterable.hasPrefix("\"") ? "[b, c]\n4\n6\n" : "[2, 3]\n4\n6\n"))
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func stdlibNamedFacadesAndPackageLocalAliases() throws {
        try withWorkspace { root in
            let sources = [("Names.kt", "@file:kotlin.jvm.JvmName(\"PublicNames\")\npackage one\ntypealias Name = String\nfun name(): Name = \"one\""), ("Values.kt", "package two\ntypealias Value = Int\nfun value(): Value = 42"), ("Main.kt", "fun main() { println(one.name()); println(two.value()) }")]
            let output = try m22Build(root: root, sources: sources, name: "facades.jar")
            try #require(output.1 == 0, "\(output.2.map(\.message))")
            let execution = try java(["-jar", output.0.path])
            #expect(execution.stdout == "one\n42\n")
            let archive = try ZipArchive(data: Data(contentsOf: output.0))
            #expect(archive.entries.contains { $0.name == "one/PublicNames.class" })
        }
    }
}
#endif
