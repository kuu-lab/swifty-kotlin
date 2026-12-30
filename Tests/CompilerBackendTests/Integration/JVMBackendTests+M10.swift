#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func classDelegationPreparationRetainsConstructorAndForwarderOrder() throws {
        let source = """
        interface Left { var value: Int; fun left(): Int }
        interface Right { fun right(): Int }
        class LeftImpl(override var value: Int) : Left {
            override fun left(): Int = value + 1
        }
        class RightImpl(val seed: Int) : Right {
            override fun right(): Int = seed + 2
        }
        fun leftFor(n: Int): Left { println("left"); return LeftImpl(n) }
        fun rightFor(n: Int): Right { println("right"); return RightImpl(n) }
        class Forward(seed: Int) : Right by rightFor(seed), Left by leftFor(seed)
        class Reverse(seed: Int) : Left by leftFor(seed), Right by rightFor(seed)
        fun main() {
            val forward = Forward(10)
            val reverse = Reverse(20)
            forward.value = 30
            println(forward.value)
            println(forward.left())
            println(forward.right())
            println(reverse.left())
            println(reverse.right())
        }
        """
        try withWorkspace { root in
            for mode in [EmitMode.jvmClass, .jvmJar] {
                try runM10(source, expected: "right\nleft\nleft\nright\n30\n31\n12\n21\n22\n", mode: mode, root: root)
            }
        }
    }

    func runM10(_ source: String, expected: String, mode: EmitMode = .jvmClass, root: URL) throws {
        let result = try compile(source, root: root, mode: mode)
        #expect(result.0 == 0, "\(result.1.map(\.message))")
        guard result.0 == 0 else { return }
        _ = try jvmTool("kotlinc", ["hello.kt", "-include-runtime", "-d", "reference.jar"], root: root)
        let reference = root.appendingPathComponent("reference.jar").path
        // Isolate official runtime classes so a missing generated user class
        // cannot silently fall back to the reference compiler's implementation.
        let archive = try ZipArchive(data: Data(contentsOf: URL(fileURLWithPath: reference)))
        let runtime = root.appendingPathComponent("official-runtime")
        for entry in archive.entries where entry.name.hasPrefix("kotlin/") && entry.name.hasSuffix(".class") {
            let file = runtime.appendingPathComponent(entry.name)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(archive.contents(of: entry)).write(to: file)
        }
        let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
        #expect(try java(["-cp", artifact + ":" + runtime.path, "HelloKt"]).stdout == expected)
        #expect(try java(["-jar", reference]).stdout == expected)
    }

    @Test
    func m10JavaAndKotlinConsumersAndConcurrentLazy() throws {
        try withWorkspace { root in
            let result = try compile("""
            package api
            import kotlin.reflect.KProperty
            var calls = 0
            val top: Int by lazy { 42 }
            lateinit var status: String
            interface Counter { fun value(n: Int = 21): Int }
            class Base: Counter { override fun value(n: Int): Int = n * 2 }
            class Forward(delegate: Counter): Counter by delegate
            interface Operation { operator fun invoke(): Int }
            class SourceOperation: Operation { override fun invoke(): Int = 42 }
            class ForwardOperation(delegate: Operation): Operation by delegate
            class NumberDelegate(private var n: Int) {
                operator fun getValue(thisRef: Any?, property: KProperty<*>): Int = n
                operator fun setValue(thisRef: Any?, property: KProperty<*>, value: Int) { n = value }
            }
            class Box {
                val number: Int by lazy { calls += 1; 42 }
                lateinit var text: String
                lateinit var restricted: String
                    private set
                var delegated: Int by NumberDelegate(20)
                fun ready(): Boolean = this::text.isInitialized
            }
            """, root: root, mode: .jvmJar)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            guard result.0 == 0 else { return }
            try """
            import api.*
            fun main() {
                println(top); status = "ok"; println(status)
                val box = Box(); println(box.ready()); box.text = "member"; println(box.text)
                println(box.number); box.delegated += 2; println(box.delegated)
                var local by NumberDelegate(1); local = 42; println(local)
                println(Forward(Base()).value())
                println(ForwardOperation(SourceOperation())())
            }
            """.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["consumer.kt", "-classpath", "hello.jar", "-include-runtime", "-d", "consumer.jar"], root: root)
            for order in ["hello.jar:consumer.jar", "consumer.jar:hello.jar"] {
                let cp = order.split(separator: ":").map { root.appendingPathComponent(String($0)).path }.joined(separator: ":")
                #expect(try java(["-cp", cp, "ConsumerKt"]).stdout == "42\nok\nfalse\nmember\n42\n22\n42\n42\n42\n")
            }
            try """
            import api.*;
            import java.util.concurrent.*;
            public class Consumer {
                public static void main(String[] args) throws Exception {
                    Box box = new Box();
                    try { box.getText(); throw new AssertionError(); }
                    catch (kotlin.UninitializedPropertyAccessException expected) {}
                    box.text = "java";
                    System.out.println(box.getText());
                    if (!java.lang.reflect.Modifier.isPrivate(Box.class.getDeclaredField("restricted").getModifiers())) throw new AssertionError();
                    box.setDelegated(42); System.out.println(box.getDelegated());
                    System.out.println(new Forward(new Base()).value(21));
                    CountDownLatch start = new CountDownLatch(1);
                    ExecutorService pool = Executors.newFixedThreadPool(16);
                    java.util.List<Future<Integer>> results = new java.util.ArrayList<>();
                    for (int i = 0; i < 64; i++) results.add(pool.submit(() -> { start.await(); return box.getNumber(); }));
                    start.countDown();
                    for (Future<Integer> result : results) if (result.get() != 42) throw new AssertionError();
                    pool.shutdown();
                    System.out.println(api.HelloKt.getCalls());
                }
            }
            """.write(to: root.appendingPathComponent("Consumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", "hello.jar:consumer.jar", "Consumer.java"], root: root)
            for order in ["hello.jar:consumer.jar", "consumer.jar:hello.jar"] {
                let cp = root.path + ":" + order.split(separator: ":").map { root.appendingPathComponent(String($0)).path }.joined(separator: ":")
                #expect(try java(["-cp", cp, "Consumer"]).stdout == "java\n42\n42\n1\n")
            }
        }
    }

    @Test(arguments: [
        "lateinit val value: String; fun main() {}",
        "lateinit var value: Int; fun main() {}",
        "lateinit var value: String?; fun main() {}",
        "class C { lateinit var value: String = \"invalid\" }; fun main() {}",
        "fun main() { val value by 42 }",
        "val number: Int = 1; fun getNumber(): Int = 2; fun main() {}",
        "val number: Int; fun main() { println(number) }"
    ])
    func m10InvalidDeclarationsPreserveExistingOutput(source: String) throws {
        try withWorkspace { root in
            let output = root.appendingPathComponent("hello.jar")
            let sentinel = Data("keep".utf8); try sentinel.write(to: output)
            let result = try compile(source, root: root, mode: .jvmJar)
            #expect(result.0 != 0)
            #expect(try Data(contentsOf: output) == sentinel)
        }
    }


}
#endif
