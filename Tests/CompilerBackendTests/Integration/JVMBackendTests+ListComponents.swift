#if canImport(Testing)
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func listComponentsAreInlineOnlyForKotlinAndPrivateToJava() throws {
        let own = try ownStdlibLibrary().path
        let official = try m11Runtime()
        for (classpath, owner) in [
            (own, "kotlin.collections.CollectionsKt"),
            (official, "kotlin.collections.CollectionsKt___CollectionsKt"),
        ] {
            let abi = try javap(["-v", "-p", "-classpath", classpath, owner])
            try #require(abi.exitCode == 0, "\(abi.stderr)")
            let lines = abi.stdout.components(separatedBy: "\n")
            for index in 1...5 {
                let declarations = lines.indices.filter {
                    lines[$0].hasPrefix("  ") && !lines[$0].hasPrefix("   ")
                        && lines[$0].contains(" component\(index)(")
                }
                try #require(declarations.count == 1)
                let method = lines.dropFirst(declarations[0]).prefix { !$0.isEmpty }.joined(separator: "\n")
                #expect(method.contains("descriptor: (Ljava/util/List;)Ljava/lang/Object;"))
                #expect(method.contains("ACC_PRIVATE, ACC_STATIC, ACC_FINAL"))
                #expect(method.contains("<T:Ljava/lang/Object;>(Ljava/util/List<+TT;>;)TT;"))
                #expect(method.contains("kotlin.internal.InlineOnly"))
            }
        }

        try withWorkspace { root in
            try """
            fun <T> direct(xs: List<T>, index: Int): T = when (index) {
                0 -> xs.component1()
                1 -> xs.component2()
                2 -> xs.component3()
                3 -> xs.component4()
                else -> xs.component5()
            }
            fun <T> fifth(xs: List<T>): T {
                val (_, _, _, _, value) = xs
                return value
            }
            """.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            let jar = root.appendingPathComponent("consumer.jar").path
            let kotlin = try jvmTool("kotlinc", [
                "-no-stdlib", "-no-reflect", "-classpath", own, "Consumer.kt", "-d", jar,
            ], root: root)
            try #require(kotlin.exitCode == 0, "\(kotlin.stderr)")
            let consumer = try javap(["-c", "-classpath", jar, "ConsumerKt"])
            try #require(consumer.exitCode == 0, "\(consumer.stderr)")
            #expect(consumer.stdout.components(separatedBy: "java/util/List.get:").count - 1 == 6)
            #expect(!consumer.stdout.contains("CollectionsKt.component"))

            try """
            import java.util.*;
            public final class Exercise {
                public static void main(String[] args) {
                    List<String> values = Arrays.asList("a", null, "c", "d", "e");
                    List<String> tracked = new AbstractList<String>() {
                        public String get(int i) { System.out.print(i); return values.get(i); }
                        public int size() { return values.size(); }
                    };
                    for (int i = 0; i < 5; ++i)
                        if (ConsumerKt.direct(tracked, i) != values.get(i)) throw new AssertionError();
                    System.out.println(ConsumerKt.fifth(tracked));
                    try {
                        ConsumerKt.fifth(Collections.singletonList("a"));
                        throw new AssertionError();
                    } catch (IndexOutOfBoundsException expected) {
                        System.out.println("short");
                    }
                }
            }
            """.write(to: root.appendingPathComponent("Exercise.java"), atomically: true, encoding: .utf8)
            let classpath = jar + ":" + own
            let runner = try jvmTool("javac", ["-proc:none", "-classpath", classpath, "Exercise.java"], root: root)
            try #require(runner.exitCode == 0, "\(runner.stderr)")
            let result = try java(["-Xverify:all", "-cp", root.path + ":" + classpath, "Exercise"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "012344e\nshort\n")
            #expect(result.stderr.isEmpty)

            try """
            class Hidden {
                Object call(java.util.List<String> xs) {
                    return kotlin.collections.CollectionsKt.component1(xs);
                }
            }
            """.write(to: root.appendingPathComponent("Hidden.java"), atomically: true, encoding: .utf8)
            let rejected = try jvmTool("javac", ["-proc:none", "-classpath", own, "Hidden.java"], root: root)
            #expect(rejected.exitCode != 0)
            #expect(rejected.stderr.contains("component1"))
        }
    }
}
#endif
