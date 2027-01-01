#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func tupleToListUsesTheTypedFacadeAndKeepsLegacyTripleABI() throws {
        let library = try ownStdlibLibrary().path
        let official = try #require(try m11Runtime().components(separatedBy: ":").first)
        try withWorkspace { root in
            let source = """
            class Item
            class LocalMember { fun toList(): String = "member" }
            class LocalReceiver
            fun LocalReceiver.toList(): String = "extension"

            fun pairInts(value: Pair<Int, Int>): List<Int> = value.toList()
            fun pairNullable(value: Pair<String?, String?>): List<String?> = value.toList()
            fun pairNumbers(value: Pair<Int, Double>): List<Number> = value.toList()
            fun pairItems(value: Pair<Item, Item>): List<Item> = value.toList()

            fun tripleInts(value: Triple<Int, Int, Int>): List<Int> = value.toList()
            fun tripleNullable(value: Triple<String?, String?, String?>): List<String?> = value.toList()
            fun tripleNumbers(value: Triple<Int, Long, Double>): List<Number> = value.toList()
            fun tripleItems(value: Triple<Item, Item, Item>): List<Item> = value.toList()

            fun main() {
                if (LocalMember().toList() != "member" || LocalReceiver().toList() != "extension") {
                    throw IllegalStateException("unexpected toList resolution")
                }
                val first = Item()
                val second = Item()
                val third = Item()
                println(pairInts(Pair(1, 2)))
                println(pairNullable(Pair("left", null)))
                println(pairNumbers(Pair(3, 4.5)))
                val two = pairItems(Pair(first, second))
                println(two[0] === first && two[1] === second)
                println(tripleInts(Triple(5, 6, 7)))
                println(tripleNullable(Triple(null, "middle", null)))
                println(tripleNumbers(Triple(8, 9L, 10.5)))
                val three = tripleItems(Triple(first, second, third))
                println(three[0] === first && three[1] === second && three[2] === third)
            }
            """
            let expected = "[1, 2]\n[left, null]\n[3, 4.5]\ntrue\n[5, 6, 7]\n[null, middle, null]\n[8, 9, 10.5]\ntrue\n"
            let tupleABI = try javap(["-cp", library, "-v", "-public", "kotlin.TuplesKt", "kotlin.Triple"])
            try #require(tupleABI.exitCode == 0, "\(tupleABI.stderr)")
            #expect(tupleABI.stdout.contains("java.util.List<T> toList(kotlin.Pair<? extends T, ? extends T>);"))
            #expect(tupleABI.stdout.contains("java.util.List<T> toList(kotlin.Triple<? extends T, ? extends T, ? extends T>);"))
            #expect(tupleABI.stdout.contains("java.util.List<java.lang.Object> toList();"))
            #expect(tupleABI.stdout.contains("Lkotlin/DeprecationLevel;.HIDDEN"))

            func verify(_ output: URL) throws {
                let run = try java(["-cp", output.path + ":" + library, "TuplesConsumerKt"])
                try #require(run.exitCode == 0, "\(run.stderr)")
                #expect(run.stdout == expected)
                #expect(run.stderr.isEmpty)
                let code = try javap(["-cp", output.path, "-p", "-c", "TuplesConsumerKt"])
                try #require(code.exitCode == 0, "\(code.stderr)")
                for receiver in ["Pair", "Triple"] {
                    let call = "kotlin/TuplesKt.toList:(Lkotlin/\(receiver);)Ljava/util/List;"
                    #expect(code.stdout.split(separator: "\n").filter { $0.contains(call) && $0.contains("invokestatic") }.count == 4)
                }
                #expect(!code.stdout.contains("kotlin/Triple.toList:()Ljava/util/List;"))
            }
            try source.write(to: root.appendingPathComponent("TuplesConsumer.kt"), atomically: true, encoding: .utf8)
            let reference = try jvmTool("kotlinc", ["TuplesConsumer.kt", "-d", "reference.jar"], root: root)
            try #require(reference.exitCode == 0, "\(reference.stderr)")
            try verify(root.appendingPathComponent("reference.jar"))
            for (name, classpath) in [("official", official), ("own", library)] {
                for mode: EmitMode in [.jvmClass, .jvmJar] {
                    let (output, exit, diagnostics) = try m22Build(
                        root: root, sources: [("TuplesConsumer.kt", source)],
                        name: name + (mode == .jvmJar ? ".jar" : "-classes"), mode: mode, classpath: [classpath]
                    )
                    try #require(exit == 0, "\(diagnostics.map(\.message))")
                    #expect(!diagnostics.contains { $0.code == "KSWIFTK-SEMA-PLATFORM" })
                    try verify(output)
                }
            }

            let wrong = """
            fun wrongPair(value: Pair<Int, Int>): List<String> = value.toList()
            fun wrongTriple(value: Triple<Int, Int, Int>): List<String> = value.toList()
            """
            let (exit, diagnostics) = try compile(wrong, root: root, classpath: [library])
            #expect(exit != 0)
            #expect(diagnostics.filter { $0.code == "KSWIFTK-SEMA-0469" }.count == 2, "\(diagnostics.map(\.message))")
        }
    }
}
#endif
