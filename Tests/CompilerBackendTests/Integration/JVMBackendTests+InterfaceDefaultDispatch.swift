#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedCollectionDiamondKeepsSourceOverrideChecks() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let collection = """
            package java.util;
            public interface Collection<E> extends Iterable<E> {
                default java.util.stream.Stream<E> stream() { return null; }
            }
            """
            try collection.write(to: root.appendingPathComponent("Collection.java"), atomically: true, encoding: .utf8)
            let platform = try jvmTool("javac", ["--release", "8", "-d", "platform", "Collection.java"], root: root)
            try #require(platform.exitCode == 0, "\(platform.stderr)")

            let producer = """
            package fixture
            interface Group<E> {
                interface Builder<E> : MutableCollection<E>
            }
            interface Sequence<E> {
                interface Builder<E> : MutableList<E>, Group.Builder<E>
            }
            interface ForeignDefaultRoot {
                fun foreignLabel(): String = "root"
                var foreignTag: String
                    get() = "tag"
                    set(value) { val ignored = value.length }
            }
            interface ForeignDefaultMiddle : ForeignDefaultRoot
            interface ForeignDefaultLeaf : ForeignDefaultMiddle
            private class Rows : Sequence.Builder<String>, MutableList<String> by arrayListOf("session")
            fun builder(): Sequence.Builder<String> = Rows()
            """
            try producer.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", "provider.jar"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let libraries = [root.appendingPathComponent("provider.jar").path, own.path]
            let classpath = [root.appendingPathComponent("platform").path] + libraries

            let source = """
            import fixture.builder
            import fixture.ForeignDefaultLeaf
            class ForeignDefaultConsumer : ForeignDefaultLeaf
            fun verifyForeignDefaults(value: ForeignDefaultConsumer): String {
                value.foreignTag = "updated"
                return value.foreignLabel() + value.foreignTag
            }
            fun main() { println(builder()[0]) }
            """
            let (app, exit, diagnostics) = try m22Build(
                root: root, sources: [("Consumer.kt", source)], name: "app.jar", classpath: classpath
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let run = try java(["-Xverify:all", "-cp", ([app.path] + libraries).joined(separator: ":"), "ConsumerKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "session\n")
            let defaults = try jvmTool("javap", ["-p", "-c", "-classpath", ([app.path] + libraries).joined(separator: ":"), "ForeignDefaultConsumer"], root: root).stdout
            #expect(defaults.contains("java.lang.String foreignLabel()"))
            #expect(defaults.contains("java.lang.String getForeignTag()"))
            #expect(defaults.contains("void setForeignTag(java.lang.String)"))

            let conflict = """
            interface Left { fun count(): Int = 1 }
            interface Right { fun count(): Int = 2 }
            interface Conflict : Left, Right
            """
            let (_, invalidExit, invalidDiagnostics) = try m22Build(
                root: root, sources: [("Conflict.kt", conflict)], name: "conflict.jar", classpath: classpath
            )
            #expect(invalidExit != 0)
            #expect(invalidDiagnostics.filter { $0.severity == .error }.map(\.code) == ["KSWIFTK-SEMA-0171"])
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar], [false, true])
    func importedMutableCollectionDiamondPreservesTypeArguments(mode: EmitMode, withPlatformCollection: Bool) throws {
        try withWorkspace { root in
            let producer = """
            package fixture
            interface Group<E> { interface Builder<E> : MutableCollection<E> }
            interface Sequence<E> { interface Builder<E> : MutableList<E>, Group.Builder<E> }
            private class Rows : Sequence.Builder<String>, MutableList<String> by arrayListOf("session")
            fun builder(): Sequence.Builder<String> = Rows()
            """
            try producer.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", "provider.jar"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            var classpath = [root.appendingPathComponent("provider.jar").path]
                + (try m11Runtime()).components(separatedBy: ":")
            if withPlatformCollection {
                let collection = """
                package java.util;
                public interface Collection<E> extends Iterable<E> {
                    default java.util.stream.Stream<E> stream() { return null; }
                }
                """
                try collection.write(to: root.appendingPathComponent("Collection.java"), atomically: true, encoding: .utf8)
                let platform = try jvmTool("javac", ["--release", "8", "-d", "platform", "Collection.java"], root: root)
                try #require(platform.exitCode == 0, "\(platform.stderr)")
                classpath.insert(root.appendingPathComponent("platform").path, at: 0)
            }
            let source = """
            import fixture.builder
            import fixture.Sequence
            fun read(value: Sequence.Builder<String>): String {
                val list: MutableList<String> = value
                val group: MutableCollection<String> = value
                return list[0]
            }
            fun main() {
                println(builder()[0])
                println(read(builder()))
            }
            """
            let (app, status, diagnostics) = try m22Build(
                root: root, sources: [("Consumer.kt", source)],
                name: mode == .jvmJar ? "app.jar" : "classes", mode: mode, classpath: classpath
            )
            try #require(status == 0, "\(diagnostics.map(\.message))")
            let run = try java(["-Xverify:all", "-cp", ([app.path] + classpath).joined(separator: ":"), "ConsumerKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "session\nsession\n")
            #expect(run.stderr.isEmpty)

            let (_, invalidStatus, invalidDiagnostics) = try m22Build(
                root: root, sources: [("Invalid.kt", """
                import fixture.builder
                fun wrong(): MutableList<Int> = builder()
                """)], name: "invalid.jar", classpath: classpath
            )
            #expect(invalidStatus != 0)
            #expect(invalidDiagnostics.contains { $0.severity == .error && $0.message.contains("type mismatch") })
        }
    }

}

extension JVMBackendTests {
    @Test
    func interfaceDefaultImplementationsMatchKotlinABI() throws {
        try withWorkspace { root in
            let result = try compile("""
            interface A { fun f() = "A"; val p2: String get() = "pA" }
            interface B : A {
                fun g() = "B"
                val p3: String get() = "pB"
                fun wide(left: Long, right: Double, tail: Long): Long = left + right.toLong() + tail
                fun discardWide(value: Long, fraction: Double) { val ignored = value + fraction.toLong() }
            }
            open class C : B
            class D : B { override fun f() = "D" }
            class E : C()
            fun main() {
                val b: B = C()
                println(b.f())
                println(b.p2)
                println(b.g())
                println(b.p3)
                println(D().f())
                println(D().p2)
            }
            """, root: root, mode: .jvmJar)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            guard result.0 == 0 else { return }

            let jar = root.appendingPathComponent("hello.jar")
            let archive = try ZipArchive(data: Data(contentsOf: jar))
            for name in ["A$DefaultImpls.class", "B$DefaultImpls.class"] {
                #expect(archive.entries.contains { $0.name == name })
            }

            let interface = try jvmTool("javap", ["-p", "-c", "-classpath", jar.path, "B"], root: root).stdout
            #expect(interface.contains("access$f$jd(B)"))
            #expect(interface.contains("access$getP2$jd(B)"))
            #expect(interface.contains("access$wide$jd(B, long, double, long)"))
            #expect(interface.contains("access$discardWide$jd(B, long, double)"))

            let defaults = try jvmTool("javap", ["-p", "-c", "-classpath", jar.path, "B$DefaultImpls"], root: root).stdout
            #expect(defaults.contains("g(B)"))
            #expect(defaults.contains("getP3(B)"))
            #expect(defaults.contains("f(B)"))
            #expect(defaults.contains("getP2(B)"))
            #expect(defaults.contains("B.access$g$jd"))
            #expect(defaults.contains("B.access$getP3$jd"))
            #expect(defaults.contains("B.access$f$jd"))
            #expect(defaults.contains("B.access$getP2$jd"))
            #expect(defaults.contains("long wide(B, long, double, long)"))
            #expect(defaults.contains("void discardWide(B, long, double)"))
            #expect(defaults.contains("B.access$wide$jd"))
            #expect(defaults.contains("B.access$discardWide$jd"))

            let implementation = try jvmTool("javap", ["-v", "-p", "-c", "-classpath", jar.path, "C"], root: root).stdout
            #expect(implementation.contains("ACC_BRIDGE"))
            #expect(implementation.contains("invokespecial") && implementation.contains("B.g"))
            #expect(implementation.contains("invokespecial") && implementation.contains("B.getP3"))
            #expect(implementation.contains("invokespecial") && implementation.contains("B.f"))
            #expect(implementation.contains("invokespecial") && implementation.contains("B.getP2"))
            #expect(implementation.contains("B.wide"))
            #expect(implementation.contains("B.discardWide"))

            let explicitOverride = try jvmTool("javap", ["-p", "-c", "-classpath", jar.path, "D"], root: root).stdout
            #expect(!explicitOverride.contains("B.f"))
            #expect(explicitOverride.contains("invokespecial") && explicitOverride.contains("B.getP2"))

            let inheritedClass = try jvmTool("javap", ["-p", "-classpath", jar.path, "E"], root: root).stdout
            #expect(!inheritedClass.contains("java.lang.String f()"))
            #expect(!inheritedClass.contains("java.lang.String getP2()"))

            #expect(try java(["-jar", jar.path]).stdout == "A\npA\nB\npB\nD\npA\n")

            try """
            public class JavaConsumer {
                public static void main(String[] args) {
                    B value = new C();
                    if (value.wide(7L, 2.0, 30L) != 39L ||
                        B.DefaultImpls.wide(value, 7L, 2.0, 30L) != 39L) {
                        throw new AssertionError("wide default argument slots");
                    }
                    value.discardWide(11L, 3.0);
                    B.DefaultImpls.discardWide(value, 11L, 3.0);
                    System.out.println(B.DefaultImpls.f(value));
                    System.out.println(B.DefaultImpls.getP2(value));
                    System.out.println(B.DefaultImpls.g(value));
                    System.out.println(B.DefaultImpls.getP3(value));
                }
            }
            """.write(to: root.appendingPathComponent("JavaConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-classpath", jar.path, "JavaConsumer.java"], root: root)
            let javaRun = try java(["-classpath", root.path + ":" + jar.path, "JavaConsumer"])
            #expect(javaRun.exitCode == 0, "\(javaRun.stderr)")
            #expect(javaRun.stdout == "A\npA\nB\npB\n")
        }
    }

    @Test
    func kotlinInterfaceDefaultsGetDefaultImplsForwarders() throws {
        try withWorkspace { root in
            let runtime = try m11Runtime()
            let result = try compile("""
            import kotlin.coroutines.*
            object ProbeKey : CoroutineContext.Key<ProbeElement>
            class ProbeElement : CoroutineContext.Element {
                override val key: CoroutineContext.Key<*> get() = ProbeKey
            }
            fun main() {
                val context: CoroutineContext = ProbeElement()
                println(context[ProbeKey] != null)
            }
            """, root: root, mode: .jvmJar, classpath: runtime.split(separator: ":").map(String.init))
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            guard result.0 == 0 else { return }

            let jar = root.appendingPathComponent("hello.jar")
            let implementation = try jvmTool("javap", ["-p", "-classpath", jar.path, "ProbeElement"], root: root).stdout
            #expect(implementation.contains("get(kotlin.coroutines.CoroutineContext$Key)"))
            #expect(implementation.contains("fold(java.lang.Object"))
            #expect(implementation.contains("minusKey(kotlin.coroutines.CoroutineContext$Key)"))
            #expect(implementation.contains("plus(kotlin.coroutines.CoroutineContext)"))

            let run = try java(["-cp", jar.path + ":" + runtime, "HelloKt"])
            #expect(run.stdout == "true\n")
            #expect(run.stderr.isEmpty)
        }
    }


    @Test
    func kuu4572PlatformMappedCollectionDefaultsUseJDKInterfaces() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let unsignedArray = try jvmTool("javap", ["-p", "-c", "-classpath", library.path, "kotlin.UByteArray"], root: root).stdout
            #expect(!unsignedArray.contains("kotlin/collections/Collection$DefaultImpls"))
            #expect(!unsignedArray.contains("kotlin/collections/Iterable$DefaultImpls"))

            let sequenceIterable = try jvmTool("javap", ["-p", "-c", "-classpath", library.path, "kotlin.sequences.SequencesKt$asIterable$1"], root: root).stdout
            #expect(!sequenceIterable.contains("kotlin/collections/Iterable$DefaultImpls"))

            let repositoryMap = try jvmTool("javap", ["-p", "-c", "-classpath", library.path, "kotlin.collections.builders.RepositoryMapBuilder"], root: root).stdout
            #expect(!repositoryMap.contains("kotlin/collections/Map.getSize"))
            #expect(repositoryMap.contains("java/util/Map.size"))
        }
    }
}
#endif
