#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func ownStdlibReadsDeclaredParameterTypes() throws {
        let official = try m11Runtime()
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try #"""
            @file:OptIn(kotlin.ExperimentalContextParameters::class)
            import kotlin.reflect.*

            class Box<T>(var item: T?, @JvmField var raw: List<T?>) {
                fun accept(values: List<T?>, count: Int = 1): Int = values.size + count
                fun <T> shadow(value: T): T = value
                context(label: String?) fun Long.report(size: Int): Int = size
                context(label: String?) val Long.summary: String get() = label ?: ""
            }
            annotation class Tag(val value: String, val order: Int = 2)
            fun plain(i: Int, text: String?, nested: List<List<String?>?>, normal: Array<String>, vararg flags: Int) = i
            fun refs(array: IntArray, vararg values: String?) = array.size
            fun String?.lengthOr(fallback: Int = 5): Int = this?.length ?: fallback
            var String.detail: List<String?>
                get() = listOf(this)
                set(value) {}
            var Int.detail: Long?
                get() = null
                set(value) {}

            fun describe(c: KCallable<*>) {
                System.out.println(c.parameters.joinToString(" | ") { "${it.kind}=${it.type}" })
            }
            fun main() {
                describe(::plain)
                describe(::refs)
                val p = ::plain.parameters
                System.out.println(p.map { "${it.index}:${it.name}:${it.type.isMarkedNullable}:${it.isVararg}" })
                System.out.println(p[0].type.classifier == Int::class)
                System.out.println(p[1].type.classifier == String::class)
                System.out.println(p[2].type.arguments.single().type!!.arguments.single().type == p[1].type)
                System.out.println(p[3].type.arguments.single().variance)
                System.out.println(::refs.parameters.last().type.arguments.single().variance)
                System.out.println(p[4].type == ::refs.parameters.first().type)
                System.out.println(p == ::plain.parameters && p[2].type.hashCode() == ::plain.parameters[2].type.hashCode())
                val box = Box<String>("a", listOf("a"))
                describe(Box::class.constructors.single())
                describe(Tag::class.constructors.single())
                describe(Box<String>::accept)
                describe(box::accept)
                val shadow = Box::class.members.first { it.name == "shadow" }
                describe(shadow)
                System.out.println(shadow.parameters[1].type.classifier == shadow.typeParameters.single())
                System.out.println(shadow.parameters[0].type.arguments.single().type!!.classifier == shadow.parameters[1].type.classifier)
                describe(String?::lengthOr)
                describe("x"::lengthOr)
                describe(Box::class.members.first { it.name == "report" })
                describe(Box::class.members.first { it.name == "summary" })
                describe(Box<String>::item.getter)
                describe(Box<String>::item.setter)
                describe(box::item.setter)
                describe(Box<String>::raw)
                describe(Box<String>::raw.setter)
                describe(String::detail.setter)
                describe("x"::detail.setter)
                describe(Int::detail.setter)
                System.out.println(box::accept.callBy(mapOf(box::accept.parameters[0] to listOf("a"))))
                System.out.println("x"::lengthOr.callBy(emptyMap()))
            }
            """#.write(to: root.appendingPathComponent("ParameterTypes.kt"), atomically: true, encoding: .utf8)
            try """
            fun Int.zero(x: Int): Int = this + x
            fun main() {
                System.out.println(Int::zero.parameters.map { it.type })
                System.out.println(Int::zero.call(1, 2))
            }
            """.write(to: root.appendingPathComponent("Zero.kt"), atomically: true, encoding: .utf8)
            try """
            import java.util.List;
            public class JavaTypes<T> {
                public void inspect(T value, List<? extends Number> up, List<? super String> down,
                                    List<?> star, T[] items, int[] ints, String... words) {}
            }
            """.write(to: root.appendingPathComponent("JavaTypes.java"), atomically: true, encoding: .utf8)
            try #"""
            fun main() {
                for (p in JavaTypes<String>::inspect.parameters) {
                    val t = p.type
                    System.out.println("$t ${t.isMarkedNullable} ${t.arguments.map { it.variance }} ${p.isVararg}")
                }
            }
            """#.write(to: root.appendingPathComponent("JavaProbe.kt"), atomically: true, encoding: .utf8)
            let javaTypes = try jvmTool("javac", ["JavaTypes.java"], root: root)
            try #require(javaTypes.exitCode == 0, "\(javaTypes.stderr)")
            let probes = ["ParameterTypesKt", "ZeroKt", "JavaProbeKt"]
            var expected: [String: String] = [:]
            for indexed in [false, true] {
                let flags = indexed ? ["-Xuse-type-table"] : []
                for (name, runtime) in [("official", official), ("owned", library.path)] {
                    let jar = name + (indexed ? "-indexed.jar" : "-inline.jar")
                    let compilation = try jvmTool("kotlinc", flags + ["-no-stdlib", "-no-reflect", "-cp", root.path + ":" + runtime,
                        "ParameterTypes.kt", "Zero.kt", "JavaProbe.kt", "-d", jar], root: root)
                    try #require(compilation.exitCode == 0, "\(compilation.stderr)")
                    let consumer = root.appendingPathComponent(jar).path + ":" + root.path
                    for probe in probes {
                        for execution in [official, library.path] {
                            let result = try java(["-Xverify:all", "-cp", consumer + ":" + execution, probe])
                            try #require(result.exitCode == 0, "\(jar) \(probe) \(result.stderr)")
                            if name == "official", !indexed, execution == official {
                                try #require(!result.stdout.isEmpty)
                                expected[probe] = result.stdout
                            }
                            #expect(result.stdout == expected[probe], "\(jar) \(probe) \(execution)")
                        }
                    }
                }
            }
        }
    }

    @Test
    func ownCompilerInvokesParameterTypeGetterOnBothClasspaths() throws {
        let library = try ownStdlibLibrary()
        for type in ["kotlin.reflect.KParameter", "kotlin.reflect.jvm.internal.RuntimeParameter"] {
            let api = try javap(["-s", "-classpath", library.path, type])
            try #require(api.exitCode == 0, "\(api.stderr)")
            #expect(api.stdout.contains("kotlin.reflect.KType getType();"))
            #expect(api.stdout.contains("descriptor: ()Lkotlin/reflect/KType;"))
        }
        let official = try m11Runtime()
        for runtime in [official, library.path] {
            try withWorkspace { root in
                let source = """
                import kotlin.reflect.KParameter
                import kotlin.reflect.KType
                fun read(p: KParameter): KType = p.type
                fun value(x: Int): Int = x
                fun main() {
                    println(read(::value.parameters[0]))
                }
                """
                let result = try compile(source, root: root, inputName: "Check.kt", classpath: runtime.components(separatedBy: ":"))
                try #require(result.0 == 0, "\(result.1.map(\.message))")
                let classes = root.appendingPathComponent("classes")
                let code = try javap(["-c", "-classpath", classes.path, "CheckKt"])
                try #require(code.exitCode == 0, "\(code.stderr)")
                #expect(code.stdout.contains("kotlin/reflect/KParameter.getType:()Lkotlin/reflect/KType;"))
                let output = try java(["-Xverify:all", "-cp", classes.path + ":" + runtime, "CheckKt"])
                try #require(output.exitCode == 0, "\(output.stderr)")
                #expect(output.stdout == "kotlin.Int\n")
            }
        }
    }
}
#endif
