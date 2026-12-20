#if canImport(Testing)
import Foundation
@testable import CompilerCore
import Testing

extension JVMBackendTests {

    @Test
    func collectionPropertyAliasesKeepJavaMethodsAndKotlinMetadata() throws {
        let library = try ownStdlibLibrary()
        let stdlib = try JVMClasspathIndex.load([library.path])
        let abstractSet = try #require(stdlib.classes["kotlin/collections/AbstractSet"])
        let size = try #require(abstractSet.methods.first { $0.name == "size" && $0.descriptor == "()I" })
        #expect(size.isFinal)
        let stdlibMetadata = try #require(stdlib.kotlinMetadata(abstractSet))
        #expect(stdlibMetadata.properties.contains { $0.getter == "getSize" })
        #expect(stdlibMetadata.functions.allSatisfy { $0.jvmName != "size" })

        try withWorkspace { root in
            let source = """
            class AliasMap(backing: Map<String, Int>) : Map<String, Int> by backing {
                override val keys: Set<String> get() = setOf("chosen")
                fun getSize(index: Int): Int = 99 + index
            }

            fun main() {
                val map = AliasMap(mapOf("one" to 1))
                println(map.size)
                println(map.keys.contains("chosen"))
                println(map.values.contains(1))
                println(map.entries.size)
                println(map.getSize(0))
            }
            """
            let compilation = try compile(source, root: root, mode: .jvmJar, classpath: [library.path])
            try #require(compilation.0 == 0, "\(compilation.1.map(\.message))")
            let jar = root.appendingPathComponent("hello.jar")
            let classpath = jar.path + ":" + library.path
            let kotlin = try java(["-Xverify:all", "-cp", classpath, "HelloKt"])
            #expect(kotlin.exitCode == 0, "\(kotlin.stderr)")
            #expect(kotlin.stdout == "1\ntrue\ntrue\n1\n99\n")

            try """
            import java.util.Collections;

            public class AliasConsumer {
                public static void main(String[] args) {
                    AliasMap map = new AliasMap(Collections.singletonMap("one", 1));
                    System.out.println(map.size());
                    System.out.println(map.getSize());
                    System.out.println(map.getSize(0));
                    System.out.println(map.getKeys().contains("chosen"));
                    System.out.println(map.getValues().contains(1));
                    System.out.println(map.getEntries().size());
                }
            }
            """.write(to: root.appendingPathComponent("AliasConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", classpath, "AliasConsumer.java"], root: root)
            let javaConsumer = try java(["-Xverify:all", "-cp", root.path + ":" + classpath, "AliasConsumer"])
            #expect(javaConsumer.exitCode == 0, "\(javaConsumer.stderr)")
            #expect(javaConsumer.stdout == "1\n1\n99\ntrue\ntrue\n1\n")

            let index = try JVMClasspathIndex.load([jar.path])
            let wrapper = try #require(index.classes["AliasMap"])
            let metadata = try #require(index.kotlinMetadata(wrapper))
            #expect(metadata.properties.contains { $0.getter == "keySet" })
            #expect(metadata.functions.filter { $0.jvmName == "getSize" }.map(\.descriptor) == ["(I)I"])
            let aliases = Set(["getKeys", "getValues", "getEntries"])
            #expect(metadata.functions.allSatisfy { !aliases.contains($0.jvmName) })
            #expect(metadata.properties.allSatisfy { $0.getter.map { !aliases.contains($0) } ?? true })
        }
    }
}
#endif
