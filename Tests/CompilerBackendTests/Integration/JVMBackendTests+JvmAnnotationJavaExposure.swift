#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {

    @Test
    func jvmStaticBridgeClassfilePolicyIsVisibleInJVMOutput() throws {
        let mode: EmitMode = .jvmClass
        func flags(in output: String, methodToken: String) -> UInt32? {
            guard let methodRange = output.range(of: methodToken),
                  let flagsRange = output[methodRange.upperBound...].range(of: "flags: (0x"),
                  let end = output[flagsRange.upperBound...].range(of: ")")
            else { return nil }
            return UInt32(output[flagsRange.upperBound..<end.lowerBound], radix: 16)
        }

        try withWorkspace { root in
            try runM4("""
            interface InterfaceHolder {
                companion object {
                    @JvmStatic fun interfaceAnswer(): Int = 7
                }
            }
            class Holder {
                companion object {
                    @JvmStatic fun unitTrace(): Unit { println("unit") }
                    @kotlin.jvm.JvmStatic @kotlin.jvm.JvmSynthetic fun hidden(): Int = 9
                    @JvmStatic private fun secret(): Int = 10
                }
            }
            fun main() {
                Holder.unitTrace()
                println(Holder.hidden())
                println(InterfaceHolder.interfaceAnswer())
            }
            """, expected: "unit\n9\n7\n", mode: .jvmClass, root: root)

            let classpath = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let holderDump = try javap(["-v", "-p", "-classpath", classpath, "Holder"])
            #expect(holderDump.exitCode == 0, "\(holderDump.stderr)")
            #expect(flags(in: holderDump.stdout, methodToken: " void unitTrace();") == 0x0019)
            #expect(flags(in: holderDump.stdout, methodToken: " int hidden();") == 0x1019)
            #expect(flags(in: holderDump.stdout, methodToken: " int secret();") == 0x001A)
            let positions = try [
                " void unitTrace();",
                " int hidden();",
                " int secret();",
            ].map { token in
                try #require(holderDump.stdout.range(of: token)?.lowerBound, Comment(rawValue: token))
            }
            #expect(positions == positions.sorted())

            let interfaceDump = try javap(["-v", "-p", "-classpath", classpath, "InterfaceHolder"])
            #expect(interfaceDump.exitCode == 0, "\(interfaceDump.stderr)")
            #expect(flags(in: interfaceDump.stdout, methodToken: " int interfaceAnswer();") == 0x0009)
        }
    }

}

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

extension JVMBackendTests {
    @Test
    func jvmSyntheticFunctionsHideFromJavaSourcesAndStayCallableFromKotlin() throws {
        let library = ("SynthLib.kt", """
            package synth

            import kotlin.jvm.JvmName
            import kotlin.jvm.JvmStatic
            import kotlin.jvm.JvmSynthetic

            class SynthLib {
                fun visible(x: Int): Int = x + 1
                @JvmSynthetic fun hidden(x: Int): Int = x + 2
                @JvmSynthetic @JvmName("renamedSynthetic") fun namedSynthetic(x: Int): Int = x + 7

                companion object {
                    @JvmStatic fun compVisible(x: Int): Int = x + 3
                    @JvmStatic @JvmSynthetic fun compHidden(x: Int): Int = x + 4
                }
            }

            @JvmSynthetic fun topHidden(x: Int): Int = x + 5
            fun topVisible(x: Int): Int = x + 6
            """)

        func isSynthetic(_ javapOutput: String, signature: String) -> Bool? {
            guard let signatureRange = javapOutput.range(of: signature) else { return nil }
            let tail = javapOutput[signatureRange.upperBound...]
            guard let flagRange = tail.range(of: "flags: (0x"),
                  let hexEnd = tail[flagRange.upperBound...].range(of: ")")
            else { return nil }
            let hex = tail[flagRange.upperBound..<hexEnd.lowerBound]
            guard let flags = UInt32(hex, radix: 16) else { return nil }
            return flags & 0x1000 != 0
        }

        try withWorkspace { root in
            let compiled = try compile("fun main() {}", root: root, mode: .jvmClass,
                                       additionalSources: [library])
            #expect(compiled.0 == 0, "\(compiled.1.map(\.message))")
            let classes = root.appendingPathComponent("classes")

            let libraryDump = try javap(["-v", "-p", "-classpath", classes.path, "synth.SynthLib"])
            #expect(libraryDump.exitCode == 0, "\(libraryDump.stderr)")
            #expect(isSynthetic(libraryDump.stdout, signature: "int hidden(int);") == true)
            #expect(isSynthetic(libraryDump.stdout, signature: "int visible(int);") == false)
            #expect(isSynthetic(libraryDump.stdout, signature: "int compHidden(int);") == true)
            #expect(isSynthetic(libraryDump.stdout, signature: "int compVisible(int);") == false)
            #expect(isSynthetic(libraryDump.stdout, signature: "int namedSynthetic$jvmName$renamedSynthetic(int);") == true)
            #expect(isSynthetic(libraryDump.stdout, signature: "int renamedSynthetic(int);") == true)

            let companionDump = try javap(["-v", "-p", "-classpath", classes.path, "synth.SynthLib$Companion"])
            #expect(companionDump.exitCode == 0, "\(companionDump.stderr)")
            #expect(isSynthetic(companionDump.stdout, signature: "int compHidden(int);") == true)
            #expect(isSynthetic(companionDump.stdout, signature: "int compVisible(int);") == false)

            let facadeDump = try javap(["-v", "-p", "-classpath", classes.path, "synth.SynthLibKt"])
            #expect(facadeDump.exitCode == 0, "\(facadeDump.stderr)")
            #expect(isSynthetic(facadeDump.stdout, signature: "int topHidden(int);") == true)
            #expect(isSynthetic(facadeDump.stdout, signature: "int topVisible(int);") == false)

            let hiddenCaller = root.appendingPathComponent("JavaHiddenCaller.java")
            try """
            import synth.SynthLib;
            import synth.SynthLibKt;

            public class JavaHiddenCaller {
                public static void main(String[] args) {
                    SynthLib s = new SynthLib();
                    System.out.println(s.hidden(1));
                    System.out.println(s.namedSynthetic(1));
                    System.out.println(SynthLib.compHidden(1));
                    System.out.println(SynthLibKt.topHidden(1));
                }
            }
            """.write(to: hiddenCaller, atomically: true, encoding: .utf8)
            var hiddenRejected = false
            do {
                _ = try javac([
                    "-XDrawDiagnostics", "-cp", classes.path,
                    "-d", root.appendingPathComponent("hidden-out").path,
                    hiddenCaller.path,
                ])
            } catch CommandRunnerError.nonZeroExit(let rejection) {
                hiddenRejected = true
                let expectedMethods = ["hidden", "namedSynthetic", "compHidden", "topHidden"]
                let diagnostics = (rejection.stderr + "\n" + rejection.stdout)
                    .split(whereSeparator: \.isNewline)
                    .filter { $0.contains("compiler.err.") }
                #expect(diagnostics.count == expectedMethods.count)
                for name in expectedMethods {
                    #expect(diagnostics.filter {
                        $0.contains("compiler.err.cant.resolve.location.args: kindname.method, \(name),")
                    }.count == 1)
                }
            }
            #expect(hiddenRejected, "javac resolved @JvmSynthetic functions")

            let visibleCaller = root.appendingPathComponent("JavaVisibleCaller.java")
            try """
            import synth.SynthLib;
            import synth.SynthLibKt;

            public class JavaVisibleCaller {
                public static void main(String[] args) {
                    SynthLib s = new SynthLib();
                    System.out.println(s.visible(1));
                    System.out.println(SynthLib.compVisible(1));
                    System.out.println(SynthLibKt.topVisible(1));
                }
            }
            """.write(to: visibleCaller, atomically: true, encoding: .utf8)
            let visibleClasses = root.appendingPathComponent("visible-out")
            let visibleCompilation = try javac([
                "-cp", classes.path,
                "-d", visibleClasses.path,
                visibleCaller.path,
            ])
            #expect(visibleCompilation.exitCode == 0, "\(visibleCompilation.stderr)")
            let visibleExecution = try java(["-cp", classes.path + ":" + visibleClasses.path, "JavaVisibleCaller"])
            #expect(visibleExecution.exitCode == 0, "\(visibleExecution.stderr)")
            #expect(visibleExecution.stdout == "2\n4\n7\n")

            let callerRoot = root.appendingPathComponent("caller")
            try FileManager.default.createDirectory(at: callerRoot, withIntermediateDirectories: true)
            let caller = """
            import synth.*

            fun main() {
                val s = SynthLib()
                println(s.hidden(1))
                println(s.namedSynthetic(1))
                println(s.visible(1))
                println(SynthLib.compHidden(1))
                println(SynthLib.compVisible(1))
                println(topHidden(1))
                println(topVisible(1))
            }
            """
            let callerCompiled = try compile(caller, root: callerRoot, mode: .jvmClass, classpath: [classes.path])
            #expect(callerCompiled.0 == 0, "\(callerCompiled.1.map(\.message))")
            let execution = try java([
                "-cp", callerRoot.appendingPathComponent("classes").path + ":" + classes.path, "HelloKt",
            ])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "3\n8\n2\n5\n4\n6\n7\n")

            let consumer = root.appendingPathComponent("Consumer.kt")
            try """
            import synth.*

            fun main() {
                val s = SynthLib()
                println(s.hidden(1))
                println(s.namedSynthetic(1))
                println(SynthLib.compHidden(1))
                println(topHidden(1))
            }
            """.write(to: consumer, atomically: true, encoding: .utf8)
            let runtime = try m11Runtime()
            var kotlincAccepted = false
            do {
                _ = try jvmTool("kotlinc", [consumer.path, "-cp", classes.path + ":" + runtime, "-d", root.appendingPathComponent("consumer-out").path], root: root)
                kotlincAccepted = true
            } catch {
                #expect(Bool(false), "kotlinc rejected the KSwiftK library: \(error)")
            }
            #expect(kotlincAccepted)
        }
    }
}
#endif
