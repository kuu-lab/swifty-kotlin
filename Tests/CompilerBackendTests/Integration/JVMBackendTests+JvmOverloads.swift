#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func jvmOverloadsExposeDefaultsToJava() throws {
        try withWorkspace { root in
            let source = #"""
            @JvmOverloads fun topLevel(base: Int = 6, increment: Int = 1): Int = base + increment
            @JvmOverloads fun String.decorate(prefix: String = "[", suffix: String = "]"): String = prefix + this + suffix
            @JvmOverloads fun wide(p0: Int = 0, p1: Int = 1, p2: Int = 2, p3: Int = 3, p4: Int = 4, p5: Int = 5, p6: Int = 6, p7: Int = 7, p8: Int = 8, p9: Int = 9, p10: Int = 10, p11: Int = 11, p12: Int = 12, p13: Int = 13, p14: Int = 14, p15: Int = 15, p16: Int = 16, p17: Int = 17, p18: Int = 18, p19: Int = 19, p20: Int = 20, p21: Int = 21, p22: Int = 22, p23: Int = 23, p24: Int = 24, p25: Int = 25, p26: Int = 26, p27: Int = 27, p28: Int = 28, p29: Int = 29, p30: Int = 30, p31: Int = 31, p32: Int = 32, p33: Int = 33): Int = p0 + p31 + p32 + p33

            class Box {
                @JvmOverloads fun value(a: Int = 40, b: Int = 2): Int = a + b
                @JvmOverloads fun boundary(a: Int = 10, required: Int, tail: Int = 3): Int = a + required + tail
                fun ordinary(a: Int = 40, b: Int = 2): Int = a + b
                @JvmOverloads fun noDefaults(value: Int): Int = value
            }

            fun main() {
                val box = Box()
                println(box.value())
                println(box.value(40))
                println(box.value(40, 2))
                println(box.ordinary())
                println(box.boundary(required = 5))
                println(topLevel())
                println("x".decorate())
                println(wide())
            }
            """#
            let runtime = try m11Runtime()
            let runtimeEntries = runtime.split(separator: ":").map(String.init)
            let compiled = try compile(source, root: root, mode: .jvmJar, classpath: runtimeEntries)
            try #require(compiled.0 == 0, "\(compiled.1.map(\.message))")

            let artifact = root.appendingPathComponent("hello.jar").path
            let kotlinOutput = try java(["-cp", artifact + ":" + runtime, "HelloKt"])
            #expect(kotlinOutput.exitCode == 0, "\(kotlinOutput.stderr)")
            #expect(kotlinOutput.stdout == "42\n42\n42\n42\n18\n7\n[x]\n96\n")
            #expect(kotlinOutput.stderr.isEmpty)

            let probe = root.appendingPathComponent("Probe.java")
            try """
            public class Probe {
                private static void assertWideParameterCount(int count) throws ReflectiveOperationException {
                    for (java.lang.reflect.Method method : Class.forName("HelloKt").getDeclaredMethods()) {
                        if (!method.getName().equals("wide") || method.getParameterCount() != count) {
                            continue;
                        }
                        boolean allInt = true;
                        for (Class<?> type : method.getParameterTypes()) {
                            allInt &= type == int.class;
                        }
                        if (allInt) {
                            return;
                        }
                    }
                    throw new AssertionError("missing wide overload with " + count + " int parameters");
                }

                private static void assertMissingMethod(String name, Class<?>... parameters) throws ReflectiveOperationException {
                    try {
                        Box.class.getDeclaredMethod(name, parameters);
                        throw new AssertionError("unexpected overload: " + name);
                    } catch (NoSuchMethodException expected) {
                    }
                }

                public static void main(String[] args) throws Exception {
                    Box box = new Box();
                    System.out.println(box.value());
                    System.out.println(box.value(40));
                    System.out.println(box.value(40, 2));
                    System.out.println(HelloKt.topLevel());
                    System.out.println(HelloKt.topLevel(6));
                    System.out.println(HelloKt.topLevel(6, 1));
                    System.out.println(box.boundary(5));
                    System.out.println(box.boundary(10, 5));
                    System.out.println(box.boundary(10, 5, 9));
                    System.out.println(box.ordinary(40, 2));
                    System.out.println(HelloKt.decorate("x"));
                    System.out.println(HelloKt.decorate("x", "<"));
                    System.out.println(HelloKt.decorate("x", "<", ">"));
                    System.out.println(HelloKt.wide());
                    System.out.println(HelloKt.wide(1));
                    for (int count : new int[] { 0, 1, 31, 32, 33, 34 }) {
                        assertWideParameterCount(count);
                    }
                    System.out.println(Class.forName("Box").getDeclaredMethod("value").invoke(box));
                    assertMissingMethod("ordinary");
                    assertMissingMethod("ordinary", int.class);
                    assertMissingMethod("noDefaults");
                }
            }
            """.write(to: probe, atomically: true, encoding: .utf8)
            let javaCompile = try javac(["-cp", artifact + ":" + runtime, "-d", root.path, probe.path])
            try #require(javaCompile.exitCode == 0, "\(javaCompile.stderr)")

            let generatedConsumer = try java(["-cp", artifact + ":" + runtime + ":" + root.path, "Probe"])
            #expect(generatedConsumer.exitCode == 0, "\(generatedConsumer.stderr)")
            #expect(generatedConsumer.stdout == "42\n42\n42\n7\n7\n7\n18\n18\n24\n42\n[x]\n<x]\n<x>\n96\n97\n42\n")
            #expect(generatedConsumer.stderr.isEmpty)

            let reference = try jvmTool("kotlinc", ["hello.kt", "-cp", runtime, "-d", "reference.jar"], root: root)
            try #require(reference.exitCode == 0, "\(reference.stderr)")
            let referenceJar = root.appendingPathComponent("reference.jar").path
            let referenceKotlinOutput = try java(["-cp", referenceJar + ":" + runtime, "HelloKt"])
            #expect(referenceKotlinOutput.exitCode == 0, "\(referenceKotlinOutput.stderr)")
            #expect(referenceKotlinOutput.stdout == kotlinOutput.stdout)

            let referenceConsumer = try java(["-cp", referenceJar + ":" + runtime + ":" + root.path, "Probe"])
            #expect(referenceConsumer.exitCode == 0, "\(referenceConsumer.stderr)")
            #expect(referenceConsumer.stdout == generatedConsumer.stdout)
            #expect(referenceConsumer.stderr.isEmpty)
        }
    }
}
#endif
