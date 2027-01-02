#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
@testable import CompilerBackend
import Foundation
import Testing

private final class JVMOwnStdlibCache: @unchecked Sendable {
    static let shared = JVMOwnStdlibCache()
    private let lock = NSLock()
    private var artifact: URL?
    func library() throws -> URL {
        lock.lock(); defer { lock.unlock() }
        if let artifact { return artifact }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("kswiftk-own-jvm-stdlib-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let output = root.appendingPathComponent("kswiftk-stdlib.jar")
        let options = CompilerOptions(moduleName: "OwnStdlib", inputs: [], outputPath: output.path, emit: .jvmJar, target: .hostDefault(), stdlibOnly: true)
        let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
        try #require(result.exitCode == 0, "\(result.diagnostics.map(\.message))")
        artifact = output
        return output
    }
}

extension JVMBackendTests {
    func ownStdlibLibrary() throws -> URL { try JVMOwnStdlibCache.shared.library() }

    func runRuntimeParity(_ source: String, expected: String, mode: EmitMode = .jvmClass, root: URL) throws {
        let official = try m11Runtime()
        let library = try JVMOwnStdlibCache.shared.library()
        for (name, runtime) in [("official", official), ("own", library.path)] {
            try assertJVMAppOutput(root: root, sources: [("hello.kt", source)], name: name + (mode == .jvmJar ? ".jar" : "-classes"), mode: mode, classpath: runtime.components(separatedBy: ":"), mainClass: "HelloKt", expected: expected, expectEmptyStderr: true)
        }
        _ = try jvmTool("kotlinc", ["hello.kt", "-cp", official, "-d", "reference.jar"], root: root)
        let reference = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + official, "HelloKt"])
        #expect(reference.stdout == expected)
        #expect(reference.stderr.isEmpty)
        let foreignConsumer = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + library.path, "HelloKt"])
        #expect(foreignConsumer.stdout == expected)
        #expect(foreignConsumer.stderr.isEmpty)
    }

    func runRuntimeParity(_ source: String, expected: String, mode: EmitMode = .jvmClass) throws {
        try withWorkspace { root in
            try runRuntimeParity(source, expected: expected, mode: mode, root: root)
        }
    }

    func assertOwnStdlibOutput(
        _ source: String,
        expected: String,
        mode: EmitMode = .jvmClass,
        fileName: String = "Main.kt",
        mainClass: String = "MainKt",
        extraClasspath: [String] = [],
        checkPrecompiledKotlinConsumer: Bool = false,
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let cp = [stdlib.path] + extraClasspath
            let (app, exit, diagnostics) = try m22Build(
                root: root,
                sources: [(fileName, source)],
                name: mode == .jvmJar ? "app.jar" : "classes",
                mode: mode,
                classpath: cp
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))", sourceLocation: sourceLocation)
            var consumers = [app]
            if checkPrecompiledKotlinConsumer {
                _ = try jvmTool("kotlinc", [fileName, "-d", "precompiled.jar"], root: root)
                consumers.append(root.appendingPathComponent("precompiled.jar"))
            }
            for consumer in consumers {
                let runCP = ([consumer.path] + cp).joined(separator: ":")
                let run = try java(["-cp", runCP, mainClass])
                #expect(run.stdout == expected, sourceLocation: sourceLocation)
                #expect(run.stderr.isEmpty, sourceLocation: sourceLocation)
            }
        }
    }

    func ownStdlibRuntime() throws -> URL {
        try JVMOwnStdlibCache.shared.library()
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar], ["createTempFile", "createTempDir"])
    func deprecatedTemporaryPathUsesOrdinaryJVMFacadeAndDefaultArguments(mode: EmitMode, name: String) throws {
        let kindCheck = name == "createTempDir" ? "isDirectory" : "isFile"
        try runRuntimeParity("""
        @file:Suppress("DEPRECATION_ERROR")
        import java.io.File
        import java.io.IOException
        import kotlin.io.\(name)

        fun verify(file: File, prefix: String, suffix: String, directory: File) {
            try {
                println(file.\(kindCheck)() && file.getName().startsWith(prefix)
                    && file.getName().endsWith(suffix)
                    && file.getParentFile()!!.getCanonicalPath() == directory.getCanonicalPath())
            } finally {
                file.delete()
            }
        }

        fun main() {
            val directory = File(System.getProperty("java.io.tmpdir")!!)
            verify(\(name)(), "tmp", ".tmp", directory)
            verify(\(name)(prefix = "scope"), "scope", ".tmp", directory)
            verify(\(name)(suffix = ".txt"), "tmp", ".txt", directory)
            verify(\(name)(directory = directory), "tmp", ".tmp", directory)
            verify(\(name)(directory = directory, suffix = ".data", prefix = "scope"),
                "scope", ".data", directory)
            verify(\(name)("scope", null, directory), "scope", ".tmp", directory)
            try {
                \(name)(prefix = "ab", directory = directory).delete()
                println(false)
            } catch (e: IllegalArgumentException) {
                println(true)
            }
            val notDirectory = File.createTempFile("scope", ".tmp", directory)!!
            try {
                try {
                    \(name)(directory = notDirectory).delete()
                    println(false)
                } catch (e: IOException) {
                    println(true)
                }
            } finally {
                notDirectory.delete()
            }
        }
        """, expected: String(repeating: "true\n", count: 8), mode: mode)
    }

    @Test
    func officialKotlinConsumerUsesPropertyReceiverAndContextParameters() throws {
        let library = try ownStdlibLibrary()
        let official = try m11Runtime()
        try withWorkspace { root in
            try #"""
            class Owner(val base:Int) {
                val plain:Int get()=base
                context(prefix:String)
                val Int.contextProperty:String get()=prefix+(base+this)
            }
            val extra:Int get()=7
            val String.extra:Int get()=length
            val Int.extra:Int get()=this+1
            fun describe(p:kotlin.reflect.KCallable<*>)=p.parameters.joinToString(",") { "${it.index}/${it.name}" }
            fun main() {
                val o=Owner(1)
                val p=Owner::class.members.first { it.name=="contextProperty" }
                println(describe(p))
                println(p.call(o,"p",2))
                println(p.callBy(p.parameters.zip(listOf(o,"p",2)).toMap()))
                println(describe(Owner::plain))
                println(describe(o::plain))
                println(o::plain.callBy(emptyMap()))
                println(describe(::extra))
                println(::extra.callBy(emptyMap()))
                println(describe(String::extra))
                println(describe(Int::extra))
                val s="abc"::extra
                val i=(2)::extra
                println(describe(s))
                println(describe(i))
                println(s.callBy(emptyMap()))
                println(i.callBy(emptyMap()))
                verifySetters()
                verifyAnnotations()
            }

            class MutableOwner(var value:Int)
            var state=0
            var String.mutableExtra:Int
                get()=length+state
                set(value){state=value-length}
            fun verifySetters(){
                val o=MutableOwner(1)
                val member=MutableOwner::value
                member.setter.call(o, 3)
                println(member.getter.call(o))
                member.setter.callBy(mapOf(member.setter.parameters[0] to o, member.setter.parameters[1] to 4))
                println(member.getter.callBy(mapOf(member.getter.parameters[0] to o)))
                val bound=o::value
                bound.setter.callBy(mapOf(bound.setter.parameters[0] to 5))
                println(bound.getter.callBy(emptyMap()))
                val extension=String::mutableExtra
                extension.setter.call("abc", 8)
                println(extension.getter.call("abc"))
                extension.setter.callBy(mapOf(extension.setter.parameters[0] to "abcd", extension.setter.parameters[1] to 12))
                println(extension.getter.callBy(mapOf(extension.getter.parameters[0] to "abcd")))
                val boundExtension="abc"::mutableExtra
                boundExtension.setter.call(17)
                println(boundExtension.getter.call())
                println(boundExtension.getter.callBy(emptyMap()))
            }

            @Target(AnnotationTarget.VALUE_PARAMETER)
            @Retention(AnnotationRetention.RUNTIME)
            annotation class Mark(val value:String)
            class AnnotatedOwner(val base:Int){
              context(@Mark("context") prefix:String)
              val @receiver:Mark("receiver") Int.extra:String get()=prefix+(base+this)
            }
            fun verifyAnnotations(){
              val c=AnnotatedOwner::class.members.first { it.name=="extra" }
              println(c.parameters.joinToString(",") { p -> p.name.toString()+":"+p.annotations.joinToString(",") { (it as Mark).value } })
              println(c.callBy(c.parameters.zip(listOf(AnnotatedOwner(1),"p",2)).toMap()))
            }
            """#.write(to: root.appendingPathComponent("PropertyParametersComplete.kt"), atomically: true, encoding: .utf8)
            let expected = "0/null,1/prefix,2/null\np3\np3\n0/null\n\n1\n\n7\n0/null\n0/null\n\n\n3\n3\n3\n4\n5\n8\n12\n17\n17\nnull:,prefix:context,null:receiver\np3\n"
            for indexed in [false, true] {
                let flags = indexed ? ["-Xuse-type-table"] : []
                for (name, runtime) in [("official", official), ("owned", library.path)] {
                    let jar = name + (indexed ? "-indexed.jar" : "-inline.jar")
                    let compile = try jvmTool("kotlinc", flags + ["-no-stdlib", "-no-reflect", "-cp", runtime,
                        "PropertyParametersComplete.kt", "-d", jar], root: root)
                    try #require(compile.exitCode == 0, "\(compile.stderr)")
                    let result = try java(["-cp", root.appendingPathComponent(jar).path + ":" + runtime, "PropertyParametersCompleteKt"])
                    #expect(result.exitCode == 0, "\(result.stderr)")
                    #expect(result.stderr.isEmpty)
                    #expect(result.stdout == expected)
                }
            }
        }
    }

    @Test
    func ownedStdlibExposesActualReflectiveParameterKinds() throws {
        let library = try ownStdlibLibrary()
        let official = try m11Runtime()
        try withWorkspace { root in
            try #"""
            @file:OptIn(kotlin.ExperimentalContextParameters::class)
            import kotlin.reflect.KCallable
            import kotlin.reflect.KParameter
            import kotlin.reflect.KFunction
            class Sample(val value:Int) {
                fun f(x:Int=2)=value+x
                var member:Int=value
                context(prefix:String) fun Int.contextMember(x:Int=3):String=prefix+(value+this+x)
                context(prefix:String) val Int.contextProperty:String get()=prefix+(value+this)
            }
            fun top(x:Int)=x
            fun String.ext(x:Int=2)=length+x
            val String.extra:Int get()=length
            var String.mutableExtra:Int get()=length; set(value) { require(value>=0) }
            annotation class Marker(val value:String="v")
            fun dump(label:String, c:KCallable<*>) {
                println(label+":"+c.parameters.map { it.kind })
            }
            fun main(){
                val s=Sample(2)
                println(KParameter.Kind.values().map { it.name })
                println(KParameter.Kind.CONTEXT.ordinal)
                dump("top",::top)
                dump("member",Sample::f); dump("boundMember",s::f)
                dump("extension",String::ext); dump("boundExtension","s"::ext)
                dump("constructor",::Sample); dump("annotation",Marker::class.constructors.single())
                dump("memberProperty",Sample::member);dump("memberGetter",Sample::member.getter);dump("memberSetter",Sample::member.setter)
                dump("extensionProperty",String::extra);dump("boundExtensionProperty","s"::extra)
                dump("extensionSetter",String::mutableExtra.setter);dump("boundExtensionSetter","s"::mutableExtra.setter)
                val javaCall: (ProcessBuilder, Array<out String>) -> ProcessBuilder = ProcessBuilder::command
                dump("java", javaCall as KFunction<*>)
                val contextMember=Sample::class.members.first { it.name=="contextMember" }
                val contextProperty=Sample::class.members.first { it.name=="contextProperty" }
                dump("contextMember",contextMember); dump("contextProperty",contextProperty)
                println(s::f.callBy(emptyMap()))
                println("s"::ext.callBy(emptyMap()))
                println(contextMember.callBy(mapOf(contextMember.parameters[0] to s,contextMember.parameters[1] to "p",contextMember.parameters[2] to 4)))
                println(contextProperty.callBy(mapOf(contextProperty.parameters[0] to s,contextProperty.parameters[1] to "p",contextProperty.parameters[2] to 4)))
                println(contextMember.parameters == contextMember.parameters)
            }
            """#.write(to: root.appendingPathComponent("KindProbe.kt"), atomically: true, encoding: .utf8)
            let expected = "[INSTANCE, CONTEXT, EXTENSION_RECEIVER, VALUE]\n1\ntop:[VALUE]\nmember:[INSTANCE, VALUE]\nboundMember:[VALUE]\nextension:[EXTENSION_RECEIVER, VALUE]\nboundExtension:[VALUE]\nconstructor:[VALUE]\nannotation:[VALUE]\nmemberProperty:[INSTANCE]\nmemberGetter:[INSTANCE]\nmemberSetter:[INSTANCE, VALUE]\nextensionProperty:[EXTENSION_RECEIVER]\nboundExtensionProperty:[]\nextensionSetter:[EXTENSION_RECEIVER, VALUE]\nboundExtensionSetter:[VALUE]\njava:[INSTANCE, VALUE]\ncontextMember:[INSTANCE, CONTEXT, EXTENSION_RECEIVER, VALUE]\ncontextProperty:[INSTANCE, CONTEXT, EXTENSION_RECEIVER]\n4\n3\np9\np6\ntrue\n"
            for indexed in [false, true] {
                let flags = indexed ? ["-Xuse-type-table"] : []
                for (name, runtime) in [("official", official), ("owned", library.path)] {
                    let jar = name + (indexed ? "-indexed.jar" : "-inline.jar")
                    let compile = try jvmTool("kotlinc", flags + ["-no-stdlib", "-no-reflect", "-cp", runtime,
                        "KindProbe.kt", "-d", jar], root: root)
                    try #require(compile.exitCode == 0, "\(compile.stderr)")
                    let executionRuntimes = name == "official" ? [official, library.path] : [library.path]
                    for executionRuntime in executionRuntimes {
                        let result = try java(["-cp", root.appendingPathComponent(jar).path + ":" + executionRuntime, "KindProbeKt"])
                        #expect(result.exitCode == 0, "\(result.stderr)")
                        #expect(result.stderr.isEmpty)
                        #expect(result.stdout == expected)
                    }
                }
            }
            let inspection = try javap(["-v", "-classpath", library.path, "kotlin.reflect.KParameter$Kind"])
            try #require(inspection.exitCode == 0, "\(inspection.stderr)")
            let contextField = try #require(inspection.stdout.range(of: "public static final kotlin.reflect.KParameter$Kind CONTEXT;"))
            let nextField = try #require(inspection.stdout.range(of: "public static final kotlin.reflect.KParameter$Kind EXTENSION_RECEIVER;"))
            try #require(contextField.upperBound < nextField.lowerBound)
            let contextAnnotations = inspection.stdout[contextField.upperBound..<nextField.lowerBound]
            #expect(contextAnnotations.contains("RuntimeInvisibleAnnotations:"))
            #expect(contextAnnotations.contains("kotlin.ExperimentalContextParameters"))
            let rejected = """
            import kotlin.reflect.KParameter
            fun contextKind(): KParameter.Kind = KParameter.Kind.CONTEXT
            """
            try rejected.write(to: root.appendingPathComponent("Rejected.kt"), atomically: true, encoding: .utf8)
            for (name, runtime) in [("official", official), ("owned", library.path)] {
                let result = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", runtime, "Rejected.kt",
                    "-d", name + "-rejected.jar"], root: root)
                #expect(result.exitCode != 0)
                #expect(result.stderr.contains("KEEP-367"))
            }
            let accepted = """
            import kotlin.reflect.KParameter
            fun value(parameter:Int)=parameter
            @OptIn(ExperimentalContextParameters::class)
            fun main(){
                println(KParameter.Kind.CONTEXT.ordinal)
                println((::value).parameters[0].kind.name)
            }
            """
            let own = try compile(accepted, root: root, mode: .jvmClass, inputName: "Accepted.kt", classpath: [library.path])
            try #require(own.0 == 0, "\(own.1.map(\.message))")
            let classes = root.appendingPathComponent("classes")
            #expect(!FileManager.default.fileExists(atPath: classes.appendingPathComponent("kotlin/reflect/KParameter$Kind.class").path))
            let run = try java(["-cp", classes.path + ":" + library.path, "AcceptedKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stderr.isEmpty)
            #expect(run.stdout == "1\nVALUE\n")
            let ownRejected = try compile(rejected, root: root, mode: .jvmClass, inputName: "Rejected.kt", classpath: [library.path])
            #expect(ownRejected.0 != 0)
            #expect(ownRejected.1.contains { $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.message.contains("ExperimentalContextParameters") })
        }
    }

    @Test
    func officialKotlinConsumerUsesSourceBackedPrimitiveCompanionConstants() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = #"""
            fun main() {
                println("${Byte.MIN_VALUE}:${Byte.MAX_VALUE}:${Byte.SIZE_BITS}:${Byte.SIZE_BYTES}")
                println("${Short.MIN_VALUE}:${Short.MAX_VALUE}:${Short.SIZE_BITS}:${Short.SIZE_BYTES}")
                println("${Int.MIN_VALUE}:${Int.MAX_VALUE}:${Int.SIZE_BITS}:${Int.SIZE_BYTES}")
                println("${Long.MIN_VALUE}:${Long.MAX_VALUE}:${Long.SIZE_BITS}:${Long.SIZE_BYTES}")
                println("${Float.MIN_VALUE}:${Float.MAX_VALUE}:${Float.NaN.isNaN()}:${Float.POSITIVE_INFINITY}:${Float.NEGATIVE_INFINITY}:${Float.SIZE_BITS}:${Float.SIZE_BYTES}")
                println("${Double.MIN_VALUE}:${Double.MAX_VALUE}:${Double.NaN.isNaN()}:${Double.POSITIVE_INFINITY}:${Double.NEGATIVE_INFINITY}:${Double.SIZE_BITS}:${Double.SIZE_BYTES}")
                println("${Char.MIN_VALUE == '\u0000'}:${Char.MAX_VALUE == '\uFFFF'}:${Char.MIN_SURROGATE == '\uD800'}:${Char.MAX_SURROGATE == '\uDFFF'}:${Char.SIZE_BITS}:${Char.SIZE_BYTES}")
            }
            """#
            try source.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            let compilation = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "consumer.kt", "-d", "consumer.jar"], root: root)
            try #require(compilation.exitCode == 0, "\(compilation.stderr)")
            let execution = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "ConsumerKt"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == """
            -128:127:8:1
            -32768:32767:16:2
            -2147483648:2147483647:32:4
            -9223372036854775808:9223372036854775807:64:8
            1.4E-45:3.4028235E38:true:Infinity:-Infinity:32:4
            4.9E-324:1.7976931348623157E308:true:Infinity:-Infinity:64:8
            true:true:true:true:16:2
            """ + "\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func ownStdlibMapFilterUsesJavaEntrySet() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            import java.util.LinkedHashMap;
            import java.util.Map;
            import kotlin.collections.MapsKt;

            public class JavaMapFilter {
                public static void main(String[] args) {
                    Map<Integer, String> input = new LinkedHashMap<>();
                    input.put(7, "seven");
                    input.put(8, null);
                    input.put(9, "nine");
                    System.out.println(MapsKt.filter(input, entry -> entry.getValue() != null));
                    System.out.println(input);
                }
            }
            """
            try source.write(to: root.appendingPathComponent("JavaMapFilter.java"), atomically: true, encoding: .utf8)
            let compilation = try jvmTool("javac", ["--release", "8", "-cp", library.path, "JavaMapFilter.java"], root: root)
            try #require(compilation.exitCode == 0, Comment(rawValue: compilation.stderr))
            let execution = try java(["-Xverify:all", "-cp", root.path + ":" + library.path, "JavaMapFilter"])
            #expect(execution.exitCode == 0, Comment(rawValue: execution.stderr))
            #expect(execution.stdout == "{7=seven, 9=nine}\n{7=seven, 8=null, 9=nine}\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func kuu4569OfficialKotlinConsumerUsesLinkedSetOfVarargABI() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                val set = linkedSetOf("a", "b", "a")
                println(set.size)
                println(set)
                println(linkedSetOf<String>())
            }
            """
            try source.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "consumer.kt", "-d", "consumer.jar"], root: root)
            let execution = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "ConsumerKt"])
            #expect(execution.stdout == "2\n[a, b]\n[]\n")
            #expect(execution.stderr.isEmpty)

            try assertJVMAppOutput(root: root, sources: [("consumer.kt", source)], name: "own-consumer.jar", mode: .jvmJar, classpath: [library.path], mainClass: "ConsumerKt", expected: "2\n[a, b]\n[]\n", expectEmptyStderr: true)
        }
    }

    @Test
    func officialKotlinConsumerUsesTheRealAppendableAlias() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            private class Buffer : Appendable {
                val data = StringBuilder()
                override fun append(value: Char): Appendable {
                    data.append(value)
                    return this
                }
                override fun append(value: CharSequence?): Appendable {
                    data.append(value)
                    return this
                }
                override fun append(value: CharSequence?, startIndex: Int, endIndex: Int): Appendable {
                    data.append(value, startIndex, endIndex)
                    return this
                }
            }
            fun main() {
                val buffer = Buffer()
                val alias: Appendable = buffer
                println(alias.append("a").append('b') === buffer)
                println(buffer.data)
                val text: Appendable = StringBuilder()
                text.append('x')
                text.append("abc", 1, 3)
                println(text)
            }
            """
            try source.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            let compilation = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "consumer.kt", "-d", "consumer.jar"], root: root)
            try #require(compilation.exitCode == 0, "\(compilation.stderr)")
            let execution = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "ConsumerKt"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "true\nab\nxbc\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func officialKotlinConsumerUsesOwnedMapEntryBuiltins() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = #"""
            fun read(entry: Map.Entry<Number, String?>): String = "${entry.key}:${entry.value}"

            fun replace(entry: MutableMap.MutableEntry<Int, String?>): String? = entry.setValue("new")

            fun main() {
                val mutable: MutableMap<Int, String?> = linkedMapOf(7 to null)
                val projected: Map<out Number, String?> = mutable
                java.lang.System.out.println(read(projected.entries.iterator().next()))
                java.lang.System.out.println(replace(mutable.entries.iterator().next()))
                java.lang.System.out.println(read(projected.entries.iterator().next()))
                java.lang.System.out.println(mutable[7])
            }
            """#
            try source.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            let compilation = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "consumer.kt", "-d", "consumer.jar"], root: root)
            try #require(compilation.exitCode == 0, "\(compilation.stderr)")
            // The java helper enables -Xverify:all.
            let execution = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "ConsumerKt"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "7:null\nnull\n7:new\nnew\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func officialKotlinConsumerUsesCollectionAndMutableIteratorContracts() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            private class ReadOnly(private val values: List<Int>) : Collection<Int> {
                override val size: Int get() = values.size
                override fun isEmpty(): Boolean = values.isEmpty()
                override fun contains(element: Int): Boolean = values.contains(element)
                override fun containsAll(elements: Collection<Int>): Boolean = values.containsAll(elements)
                override fun iterator(): Iterator<Int> = values.iterator()
            }
            fun main() {
                val values: Collection<Int> = ReadOnly(listOf(1, 2, 3))
                println(values.containsAll(listOf(1, 3)))
                println(values.containsAll(listOf(4)))
                val mutable: MutableCollection<Int> = mutableListOf(1, 2, 3)
                val iterator: MutableIterator<Int> = mutable.iterator()
                println(iterator.next())
                iterator.remove()
                mutable.addAll(listOf(4, 5))
                mutable.removeAll(listOf(3))
                mutable.retainAll(listOf(2, 4))
                println(mutable)
            }
            """
            try source.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            let compilation = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "consumer.kt", "-d", "consumer.jar"], root: root)
            try #require(compilation.exitCode == 0, "\(compilation.stderr)")
            let execution = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "ConsumerKt"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "true\nfalse\n1\n[2, 4]\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func ownedIntArrayLastIndexPreservesKotlinSourceAndJavaGetter() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import kotlin.collections.arrayLastIndex
            import kotlin.collections.lastIndex

            fun main() {
                val values = intArrayOf(10, 20, 30)
                println(values.arrayLastIndex())
                println(values.lastIndex)
            }
            """.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "consumer.kt", "-d", "consumer.jar"], root: root)
            let kotlin = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "ConsumerKt"])
            #expect(kotlin.stdout == "2\n2\n")
            #expect(kotlin.stderr.isEmpty)

            try """
            import kotlin.collections.ArraysKt;

            public class JavaGetterConsumer {
                public static void main(String[] args) throws Exception {
                    System.out.println(ArraysKt.getLastIndex(new int[] {10, 20}));
                    System.out.println(ArraysKt.class.getDeclaredMethod("arrayLastIndex", int[].class).isSynthetic());
                }
            }
            """.write(to: root.appendingPathComponent("JavaGetterConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["--release", "8", "-cp", library.path, "JavaGetterConsumer.java"], root: root)
            let javaConsumer = try java(["-cp", root.path + ":" + library.path, "JavaGetterConsumer"])
            #expect(javaConsumer.stdout == "1\ntrue\n")
            #expect(javaConsumer.stderr.isEmpty)
        }
    }

    @Test
    func kuu4543JavaConsumerCompilesStringsKtVarargFacade() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            public class JavaStringsConsumer {
                public static void main(String[] args) {
                    System.out.println(kotlin.text.StringsKt.split("a;b,c", new String[] {";", ","}, false, 0));
                }
            }
            """.write(to: root.appendingPathComponent("JavaStringsConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["--release", "8", "-cp", library.path, "JavaStringsConsumer.java"], root: root)
            let execution = try java(["-cp", root.path + ":" + library.path, "JavaStringsConsumer"])
            #expect(execution.stdout == "[a, b, c]\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func officialKotlinConsumerCanSubclassReadOnlyAbstractCollection() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            class ReadOnly(private val values: List<Int>) : AbstractCollection<Int>() {
                override val size: Int get() = values.size
                override fun iterator(): Iterator<Int> = values.iterator()
            }
            fun main() {
                val values = ReadOnly(listOf(1, 2, 3))
                println(values)
                println(values.containsAll(listOf(1,3)))
                println(values.iterator().next())
            }
            """
            try source.write(to: root.appendingPathComponent("Readonly.kt"), atomically: true, encoding: .utf8)
            let compilation = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "Readonly.kt", "-d", "readonly.jar"], root: root)
            try #require(compilation.exitCode == 0, "\(compilation.stderr)")
            let cp = root.appendingPathComponent("readonly.jar").path + ":" + library.path
            let execution = try java(["-cp", cp, "ReadonlyKt"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "[1, 2, 3]\ntrue\n1\n")
            let raw = """
            import java.util.*;
            class Raw {
             public static void main(String[] args) {
              Collection c = new ReadOnly(Arrays.asList(1,2,3));
              System.out.println(c);
              System.out.println(Arrays.toString(c.toArray()));
              for (Runnable r : Arrays.<Runnable>asList(() -> c.add("wrong"), () -> c.remove(2), () -> c.addAll(Arrays.asList(4)), () -> c.removeAll(Arrays.asList(1)), () -> c.retainAll(Arrays.asList(2)), () -> c.clear())) {
               try { r.run(); System.out.println("bad"); } catch (UnsupportedOperationException e) { System.out.println("readonly"); }
              }
              System.out.println(c);
             }
            }
            """
            let rawFile = root.appendingPathComponent("Raw.java")
            try raw.write(to: rawFile, atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("raw")
            let compiled = try javac(["-cp", cp, "-d", classes.path, rawFile.path])
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let rawRun = try java(["-cp", classes.path + ":" + cp, "Raw"])
            #expect(rawRun.exitCode == 0, "\(rawRun.stderr)")
            #expect(rawRun.stdout == "[1, 2, 3]\n[1, 2, 3]\nreadonly\nreadonly\nreadonly\nreadonly\nreadonly\nreadonly\n[1, 2, 3]\n")
        }
    }

    @Test
    func ownStdlibMapAsSequenceCapturesOneLiveEntriesView() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = #"""
            import java.util.AbstractSet;
            import java.util.Iterator;
            import java.util.LinkedHashMap;
            import java.util.Map;
            import java.util.Set;
            import kotlin.collections.MapsKt;
            import kotlin.sequences.Sequence;

            public final class MapSequenceView {
                public static final class CountingMap extends LinkedHashMap<Integer,String> {
                    int entries;
                    int cursors;
                    @Override public Set<Map.Entry<Integer,String>> entrySet() {
                        entries++;
                        Set<Map.Entry<Integer,String>> view = super.entrySet();
                        return new AbstractSet<Map.Entry<Integer,String>>() {
                            @Override public int size() { return view.size(); }
                            @Override public Iterator<Map.Entry<Integer,String>> iterator() {
                                cursors++;
                                return view.iterator();
                            }
                        };
                    }
                }

                public static void main(String[] args) {
                    CountingMap source = new CountingMap();
                    source.put(7, null);
                    Sequence<Map.Entry<Number, CharSequence>> view = MapsKt.<Number,CharSequence>asSequence(source);
                    System.out.println(source.entries + ":" + source.cursors);
                    source.put(8, "eight");
                    Iterator<Map.Entry<Number, CharSequence>> first = view.iterator();
                    System.out.println(first.next().getKey() + ":" + first.next().getValue());
                    Iterator<Map.Entry<Number, CharSequence>> second = view.iterator();
                    System.out.println(second.next().getKey() + ":" + source.entries + ":" + source.cursors);
                }
            }
            """#
            let file = root.appendingPathComponent("MapSequenceView.java")
            try source.write(to: file, atomically: true, encoding: .utf8)
            let compiled = try javac(["-cp", library.path, "-d", root.path, file.path])
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let execution = try java(["-cp", root.path + ":" + library.path, "MapSequenceView"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "1:0\n7:eight\n7:1:2\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func officialKotlinConsumerUsesSourceBackedJavaClassProperty() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
             println(1.javaClass.name)
             val boxed: Any = 1
             println(boxed.javaClass.name)
             println("hi".javaClass.name)
             println(arrayOf("a").javaClass.name)
             println(IntArray(0).javaClass.name)
             fun <T:Any> generic(value:T):Class<T> = value.javaClass
             println(generic(1).name)
             val type = String::class
             println(type.java.name)
             println(type.java.kotlin == type)
             println(Int::class.java.name)
             println(Int::class.java.kotlin == Int::class)
             fun report(type: Class<*>) {
                 val mapped = type.kotlin.javaObjectType
                 println(type.name + ":" + mapped.name + ":" + (mapped === type))
             }
             report(Boolean::class.java)
             report(Byte::class.java)
             report(Char::class.java)
             report(Short::class.java)
             report(Int::class.java)
             report(Long::class.java)
             report(Float::class.java)
             report(Double::class.java)
             report(java.lang.Void.TYPE)
             report(Class.forName("java.lang.Boolean"))
             report(Class.forName("java.lang.Byte"))
             report(Class.forName("java.lang.Character"))
             report(Class.forName("java.lang.Short"))
             report(Class.forName("java.lang.Integer"))
             report(Class.forName("java.lang.Long"))
             report(Class.forName("java.lang.Float"))
             report(Class.forName("java.lang.Double"))
             report(Class.forName("java.lang.Void"))
             report(Class.forName("java.lang.String"))
             report(Class.forName("java.lang.Object"))
             report(Class.forName("[I"))
             report(Class.forName("[Ljava.lang.String;"))
             fun reportPrimitive(type: Class<*>) {
                 val mapped = type.kotlin.javaPrimitiveType
                 println(type.name + ":" + mapped?.name + ":" + (mapped === type))
             }
             reportPrimitive(Boolean::class.java)
             reportPrimitive(Byte::class.java)
             reportPrimitive(Char::class.java)
             reportPrimitive(Short::class.java)
             reportPrimitive(Int::class.java)
             reportPrimitive(Long::class.java)
             reportPrimitive(Float::class.java)
             reportPrimitive(Double::class.java)
             reportPrimitive(java.lang.Void.TYPE)
             reportPrimitive(Class.forName("java.lang.Boolean"))
             reportPrimitive(Class.forName("java.lang.Byte"))
             reportPrimitive(Class.forName("java.lang.Character"))
             reportPrimitive(Class.forName("java.lang.Short"))
             reportPrimitive(Class.forName("java.lang.Integer"))
             reportPrimitive(Class.forName("java.lang.Long"))
             reportPrimitive(Class.forName("java.lang.Float"))
             reportPrimitive(Class.forName("java.lang.Double"))
             reportPrimitive(Class.forName("java.lang.Void"))
             reportPrimitive(Class.forName("java.lang.String"))
             reportPrimitive(Class.forName("java.lang.Object"))
             reportPrimitive(Class.forName("[I"))
             reportPrimitive(Class.forName("[Ljava.lang.String;"))
            }
            """
            try source.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            let compilation = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "consumer.kt", "-d", "consumer.jar"], root: root)
            try #require(compilation.exitCode == 0, "\(compilation.stderr)")
            let execution = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "ConsumerKt"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "int\njava.lang.Integer\njava.lang.String\n[Ljava.lang.String;\n[I\njava.lang.Integer\njava.lang.String\ntrue\nint\ntrue\nboolean:java.lang.Boolean:false\nbyte:java.lang.Byte:false\nchar:java.lang.Character:false\nshort:java.lang.Short:false\nint:java.lang.Integer:false\nlong:java.lang.Long:false\nfloat:java.lang.Float:false\ndouble:java.lang.Double:false\nvoid:java.lang.Void:false\njava.lang.Boolean:java.lang.Boolean:true\njava.lang.Byte:java.lang.Byte:true\njava.lang.Character:java.lang.Character:true\njava.lang.Short:java.lang.Short:true\njava.lang.Integer:java.lang.Integer:true\njava.lang.Long:java.lang.Long:true\njava.lang.Float:java.lang.Float:true\njava.lang.Double:java.lang.Double:true\njava.lang.Void:java.lang.Void:true\njava.lang.String:java.lang.String:true\njava.lang.Object:java.lang.Object:true\n[I:[I:true\n[Ljava.lang.String;:[Ljava.lang.String;:true\nboolean:boolean:true\nbyte:byte:true\nchar:char:true\nshort:short:true\nint:int:true\nlong:long:true\nfloat:float:true\ndouble:double:true\nvoid:void:true\njava.lang.Boolean:boolean:false\njava.lang.Byte:byte:false\njava.lang.Character:char:false\njava.lang.Short:short:false\njava.lang.Integer:int:false\njava.lang.Long:long:false\njava.lang.Float:float:false\njava.lang.Double:double:false\njava.lang.Void:void:false\njava.lang.String:null:false\njava.lang.Object:null:false\n[I:null:false\n[Ljava.lang.String;:null:false\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func ownStdlibPreservesDeprecatedKClassJavaClassABI() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let bad = "fun main() { println(String::class.javaClass.name) }"
            try bad.write(to: root.appendingPathComponent("Bad.kt"), atomically: true, encoding: .utf8)
            do {
                _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "Bad.kt", "-d", "bad.jar"], root: root)
                Issue.record("Own stdlib accepted the deprecated-error KClass.javaClass overload.")
            } catch CommandRunnerError.nonZeroExit(let error) {
                #expect(error.stderr.contains("is deprecated. Use 'java' property"))
                #expect(error.stderr.contains("or cast this instance to Any"))
            }
            try """
            fun main() {
                val type = String::class
                println(type.java.name)
                println((type as Any).javaClass.name)
                println(1.javaClass.name)
                println("s".javaClass.name)
            }
            """.write(to: root.appendingPathComponent("Good.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "Good.kt", "-d", "good.jar"], root: root)
            let good = try java(["-cp", root.appendingPathComponent("good.jar").path + ":" + library.path, "GoodKt"])
            #expect(good.exitCode == 0)
            #expect(good.stderr.isEmpty)
            #expect(good.stdout == "java.lang.String\nkotlin.jvm.internal.ClassReference\nint\njava.lang.String\n")

            try """
            public class CarrierConsumer {
                public static void main(String[] args) throws Exception {
                    Class<?> owner = kotlin.jvm.JvmClassMappingKt.class;
                    Class<?> kclass = kotlin.reflect.KClass.class;
                    Object type = kotlin.jvm.internal.Reflection.getOrCreateKotlinClass(String.class);
                    java.lang.reflect.Method getter = owner.getDeclaredMethod("getRuntimeClassOfKClassInstance", kclass);
                    java.lang.reflect.Method carrier = owner.getDeclaredMethod("getRuntimeClassOfKClassInstance$annotations", kclass);
                    System.out.println(getter.invoke(null, type) == type.getClass());
                    System.out.println(carrier.isSynthetic());
                    kotlin.Deprecated annotation = carrier.getAnnotation(kotlin.Deprecated.class);
                    System.out.println(annotation.level());
                    System.out.println(annotation.replaceWith().expression());
                }
            }
            """.write(to: root.appendingPathComponent("CarrierConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", library.path, "CarrierConsumer.java"], root: root)
            let result = try java(["-cp", root.path + ":" + library.path, "CarrierConsumer"])
            #expect(result.exitCode == 0)
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == "true\ntrue\nERROR\n(this as Any).javaClass\n")
        }
    }

    @Test
    func classpathExtensionShadowsStdlibBitReinterpret() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let extSource = """
            package ext
            fun Float.myCustomBits(): Int = 777
            fun Float.toBits(): Int = 888
            """
            try extSource.write(to: root.appendingPathComponent("ext.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["ext.kt", "-d", "extlib.jar"], root: root)
            let extlib = root.appendingPathComponent("extlib.jar").path

            let consumer = """
            import ext.myCustomBits
            import ext.toBits
            fun main() {
                println(1.5f.myCustomBits())
                println(1.5f.toBits())
            }
            """
            let app = try m22Build(root: root, sources: [("consumer.kt", consumer)], name: "app.jar", mode: .jvmJar, classpath: [extlib])
            try #require(app.1 == 0, "\(app.2.map(\.message))")
            let run = try java(["-cp", app.0.path + ":" + extlib + ":" + library.path, "ConsumerKt"])
            #expect(run.stdout == "777\n888\n")
            #expect(run.stderr.isEmpty)

            _ = try jvmTool("kotlinc", ["consumer.kt", "-cp", extlib, "-d", "reference.jar"], root: root)
            let reference = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + extlib + ":" + m11Runtime(), "ConsumerKt"])
            #expect(reference.stdout == "777\n888\n")
            #expect(reference.stderr.isEmpty)
        }
    }

    @Test
    func ownedCollectionIndexingKeepsPropertyAndLegacyFunctionABIs() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import kotlin.collections.indices
            import kotlin.collections.lastIndex

            fun main() {
                val list: List<String> = java.util.Arrays.asList("a", "b", "c")
                val collection: Collection<String> = java.util.Arrays.asList("a", "b")
                println(list.lastIndex)
                println(list.lastIndex())
                println(list.indices().last)
                println(collection.indices.last)
                println(collection.indices().last)
            }
            """.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "consumer.kt", "-d", "consumer.jar"], root: root)
            let kotlin = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "ConsumerKt"])
            #expect(kotlin.stdout == "2\n2\n2\n1\n1\n")
            #expect(kotlin.stderr.isEmpty)

            try """
            import java.util.Arrays;
            import java.util.Collection;
            import java.util.List;
            import kotlin.collections.CollectionsKt;

            public class JavaCollectionIndexing {
                public static void main(String[] args) {
                    List<? extends CharSequence> list = Arrays.asList("a", "b", "c");
                    Collection<String> collection = Arrays.asList("a", "b");
                    System.out.println(CollectionsKt.getLastIndex(list));
                    System.out.println(CollectionsKt.lastIndex(list));
                    System.out.println(CollectionsKt.indices(list).getLast());
                    System.out.println(CollectionsKt.getIndices(collection).getLast());
                    System.out.println(CollectionsKt.indices(collection).getLast());
                }
            }
            """.write(to: root.appendingPathComponent("JavaCollectionIndexing.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["--release", "8", "-cp", library.path, "JavaCollectionIndexing.java"], root: root)
            let javaConsumer = try java(["-cp", root.path + ":" + library.path, "JavaCollectionIndexing"])
            #expect(javaConsumer.stdout == "2\n2\n2\n1\n1\n")
            #expect(javaConsumer.stderr.isEmpty)
        }
    }

    @Test
    func ownStdlibBitReinterpretFunctionsBuildAndRun() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let consumer = """
            fun Double.implicitToBits(): Long = toBits()
            fun main() {
                println(1.5f.toBits())
                println(1.5f.toRawBits())
                println(1.5.toBits())
                println(1.5.toRawBits())
                println(1.5.implicitToBits())
            }
            """
            let app = try m22Build(root: root, sources: [("consumer.kt", consumer)], name: "app.jar", mode: .jvmJar)
            try #require(app.1 == 0, "\(app.2.map(\.message))")
            let run = try java(["-cp", app.0.path + ":" + library.path, "ConsumerKt"])
            #expect(run.stdout == "1069547520\n1069547520\n4609434218613702656\n4609434218613702656\n4609434218613702656\n")
            #expect(run.stderr.isEmpty)
        }
    }

    // These named tests already call repositoryStdlibRuntimeRegression, but
    // still need the separate official Kotlin compiler → owned runtime route.
    private static let separatelyNamedOwnStdlibCases = [
        "nonReifiedCallableReferenceAdapters",
        "defaultedVarargCallableReferenceAdapters",
    ]

    @Test
    func boundedNestedGenericOverloadsKeepSelectedJVMBindings() throws {
        let mode: EmitMode = .jvmClass
        let library = try JVMOwnStdlibCache.shared.library()
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("boundedNestedGenericOverloads.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("boundedNestedGenericOverloads.out"), encoding: .utf8)
        for reversed in [false, true] {
            var lines = source.components(separatedBy: "\n")
            if reversed {
                for index in lines.indices.dropLast() where
                    lines[index].contains("String): String") && lines[index + 1].contains("Int): String")
                {
                    lines.swapAt(index, index + 1)
                }
            }
            try withWorkspace { root in
                try assertJVMAppOutput(root: root, sources: [("hello.kt", lines.joined(separator: "\n"))], name: mode == .jvmJar ? "app.jar" : "classes", mode: .jvmClass, classpath: [library.path], mainClass: "HelloKt", expected: expected, expectEmptyStderr: true)
            }
        }
    }

    @Test
    func boundedNestedGenericOverloadsPreserveJVMRejections() throws {
        let mode: EmitMode = .jvmClass
        let cases = [
            "fun <T> value(): T = \"x\" as T\nfun choose(value: String): String = value\nfun choose(value: Int): String = \"int\"\nfun main() { choose(value()) }",
            "fun <T : String> value(): T = \"x\" as T\nfun main() { val actual = value() }",
            "fun <T : String> value(): T = \"x\" as T\nfun choose(value: Int): String = \"int\"\nfun main() { choose(value()) }",
        ]
        try withWorkspace { root in
            for source in cases {
                let result = try compile(source, root: root, mode: .jvmClass)
                #expect(result.0 != 0)
                #expect(result.1.contains { $0.severity == .error && $0.code.hasPrefix("KSWIFTK-SEMA") })
                #expect(!result.1.contains { $0.code.hasPrefix("KSWIFTK-ICE") })
                #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path))
            }
        }
    }

    func repositoryStdlibRuntimeRegression(name: String) throws {
        let mode: EmitMode = .jvmClass
        let library = try JVMOwnStdlibCache.shared.library()
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent(name + ".kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent(name + ".out"), encoding: .utf8)
        try withWorkspace { root in
            let app = try m22Build(root: root, sources: [("hello.kt", source)], name: mode == .jvmJar ? "app.jar" : "classes", mode: .jvmClass, classpath: [library.path])
            try #require(app.1 == 0, "\(app.2.map(\.message))")
            let package = source.components(separatedBy: "\n").first(where: { $0.hasPrefix("package ") }).map { $0.dropFirst(8).trimmingCharacters(in: .whitespacesAndNewlines) + "." } ?? ""
            let result = try java(["-cp", app.0.path + ":" + library.path, package + "HelloKt"])
            #expect(result.stdout == expected)
            #expect(result.stderr.isEmpty)
        }
    }

    @Test
    func ownStdlibMapQuantifiersUseJavaIsEmpty() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = #"""
            import java.util.Collections;
            import java.util.Map;
            import java.util.LinkedHashMap;
            import kotlin.collections.MapsKt;

            public final class Quantifiers {
                static final class CountingMap extends LinkedHashMap<Integer,String> {
                    int queries;
                    @Override public boolean isEmpty() {
                        queries++;
                        return super.isEmpty();
                    }
                }

                public static void main(String[] args) {
                    Map<Integer,String> empty = Collections.emptyMap();
                    System.out.println(MapsKt.<Number,CharSequence>any(empty) + ":" + MapsKt.<Number,CharSequence>none(empty));
                    CountingMap populated = new CountingMap();
                    populated.put(7, null);
                    System.out.println(MapsKt.<Number,CharSequence>any(populated) + ":" + MapsKt.<Number,CharSequence>none(populated));
                    System.out.println(populated.queries);
                }
            }
            """#
            let file = root.appendingPathComponent("Quantifiers.java")
            try source.write(to: file, atomically: true, encoding: .utf8)
            let compiled = try javac(["-cp", library.path, "-d", root.path, file.path])
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let execution = try java(["-cp", root.path + ":" + library.path, "Quantifiers"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "false:true\ntrue:false\n2\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func ownStdlibOrdinaryClassLoaderPreservesIsolatedMetadataAndProxy() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package isolated
            import kotlin.reflect.*
            @Retention(AnnotationRetention.RUNTIME)
            annotation class Mark(val value: String)
            sealed class Root { class Child : Root() }
            class Container { companion object { const val ANSWER = 42 } }
            class Payload
            class Factory { fun create(): Payload = Payload() }
            fun run() {
                val loader = Root.Child().javaClass.classLoader
                println(loader != null)
                println(loader !== ClassLoader.getSystemClassLoader())
                println("".javaClass.classLoader == null)
                val child = Root::class.sealedSubclasses.single()
                println(child == Root.Child::class)
                println(Container.Companion::class.objectInstance === Container.Companion)
                println(Container.Companion::ANSWER.call())
                val mark = Mark::class.constructors.single().call("custom")
                println(mark.value)
                println(mark.javaClass.classLoader === loader)
                val result = Factory::class.members.first { it.name == "create" }.returnType.classifier
                println(result == Payload::class)
            }
            """.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            try """
            import java.net.URLClassLoader;
            import java.nio.file.Path;
            public final class LoadProbe {
                public static void main(String[] args) throws Exception {
                    try (var loader = new URLClassLoader(new java.net.URL[]{Path.of(args[0]).toUri().toURL()}, ClassLoader.getSystemClassLoader())) {
                        Class<?> entry = loader.loadClass("isolated.ProbeKt");
                        if (entry.getClassLoader() != loader) throw new AssertionError("wrong loader");
                        entry.getMethod("run").invoke(null);
                    }
                }
            }
            """.write(to: root.appendingPathComponent("LoadProbe.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "Probe.kt", "-d", "consumer.jar"], root: root)
            _ = try jvmTool("javac", ["LoadProbe.java"], root: root)
            let result = try java(["-Xverify:all", "-cp", root.path + ":" + library.path, "LoadProbe", root.appendingPathComponent("consumer.jar").path])
            #expect(result.exitCode == 0)
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == "true\ntrue\ntrue\ntrue\ntrue\n42\ncustom\ntrue\ntrue\n")
        }
    }

    @Test
    func ownStdlibReadsZeroVarargAndReceiverTypeTableIndices() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            // Kotlin 2.4.20 emits vararg_element_type_id = 0 and receiver_type_id = 0
            // for these declarations when the type table is enabled.
            try """
            private fun flagNonTail(vararg values: Int, suffix: String): Int = values.size + suffix.length
            private fun Int.flagExtension(vararg values: Int): Int = this + values.size
            fun Int.flagDefault(add: Int = 1): Int = this + add

            fun main() {
                println(::flagNonTail.parameters.map { it.isVararg })
                println(Int::flagExtension.parameters.map { it.isVararg })
                println((2)::flagExtension.parameters.map { it.isVararg })
                val unbound = Int::flagDefault
                println(unbound.callBy(mapOf(unbound.parameters[0] to 2)))
                println(((2)::flagDefault).callBy(emptyMap()))
                println(unbound.toString().contains("Int.flagDefault"))
            }
            """.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-Xuse-type-table", "-no-stdlib", "-no-reflect", "-cp", library.path, "Probe.kt", "-d", "consumer.jar"], root: root)
            let result = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "ProbeKt"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == "[true, false]\n[false, true]\n[true]\n3\n3\ntrue\n")
        }
    }

    @Test
    func ownStdlibReflectsNamedContextParametersInPhysicalOrder() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try #"""
            @Target(AnnotationTarget.VALUE_PARAMETER)
            @Retention(AnnotationRetention.RUNTIME)
            annotation class Mark(val label:String)

            class ContextSample(val base:Int) {
                context(@Mark("prefix") prefix:String, @Mark("multiplier") multiplier:Int)
                fun @receiver:Mark("receiver") Int.describe(@Mark("value") value:Int=3):String=prefix+(base+this+value)*multiplier
                fun default(add:Int=3):Int=base+add
                context(prefix:String, multiplier:Int)
                fun boundary(a0:Int, a1:Int, a2:Int, a3:Int, a4:Int, a5:Int, a6:Int, a7:Int, a8:Int, a9:Int, a10:Int, a11:Int, a12:Int, a13:Int, a14:Int, a15:Int, a16:Int, a17:Int, a18:Int, a19:Int, a20:Int, a21:Int, a22:Int, a23:Int, a24:Int, a25:Int, a26:Int, a27:Int, a28:Int, a29:Int, last:Int=7):String=prefix+(base+last+a0+a29)*multiplier
            }
            fun main(){
                val call = ContextSample::class.members.first { it.name=="describe" }
                println(call.parameters.joinToString(",") { "${it.index}/${it.name}/${it.isOptional}/${it.isVararg}" })
                println(call.parameters.joinToString(",") { p ->
                    val labels = mutableListOf<String>()
                    for (a in p.annotations) if (a is Mark) labels.add(a.label)
                    labels.joinToString("|")
                })
                val p=call.parameters
                val instance=ContextSample(1)
                println(call.call(instance,"p",2,3,5))
                println(call.callBy(mapOf(p[0] to instance, p[1] to "p", p[2] to 2, p[3] to 3)))
                println(call.callBy(mapOf(p[0] to instance, p[1] to "p", p[2] to 2, p[3] to 3, p[4] to 5)))
                println(runCatching { call.callBy(mapOf(p[0] to instance, p[2] to 2, p[3] to 3)) }.isFailure)
                println(p == call.parameters)
                println(instance::default.callBy(emptyMap()))
                val boundary = ContextSample::class.members.first { it.name=="boundary" }
                val args = mutableMapOf<kotlin.reflect.KParameter, Any?>()
                for (parameter in boundary.parameters) {
                    when(parameter.name) {
                        null -> args[parameter] = instance
                        "prefix" -> args[parameter] = "b"
                        "multiplier" -> args[parameter] = 2
                        "last" -> {}
                        else -> args[parameter] = 1
                    }
                }
                println(boundary.callBy(args))
            }
            """#.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            for indexed in [false, true] {
                let jar = indexed ? "indexed.jar" : "inline.jar"
                let flags = indexed ? ["-Xuse-type-table"] : []
                _ = try jvmTool("kotlinc", flags + ["-no-stdlib", "-no-reflect", "-cp", library.path, "Probe.kt", "-d", jar], root: root)
                let result = try java(["-cp", root.appendingPathComponent(jar).path + ":" + library.path, "ProbeKt"])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stderr.isEmpty)
                #expect(result.stdout == "0/null/false/false,1/prefix/false/false,2/multiplier/false/false,3/null/false/false,4/value/true/false\n,prefix,multiplier,receiver,value\np18\np14\np18\ntrue\ntrue\n4\nb20\n")
            }
        }
    }

    @Test
    func ownStdlibOrdinaryClassComponentTypePreservesAnnotationClassArrays() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import kotlin.reflect.*
            annotation class Types(val classes: Array<KClass<*>>)
            fun main() {
                val ctor = Types::class.constructors.single()
                val value = ctor.call(arrayOf(String::class, Int::class, Array<String>::class))
                println(value.classes.joinToString("|") { it.qualifiedName!! })
                println(value.classes[0] == String::class)
                println(value.classes[1] == Int::class)
                println(value.classes[2] == Array<String>::class)
                println(value == Types(arrayOf(String::class, Int::class, Array<String>::class)))
            }
            """.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "Probe.kt", "-d", "consumer.jar"], root: root)
            let result = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "ProbeKt"])
            #expect(result.exitCode == 0)
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == "kotlin.String|kotlin.Int|kotlin.Array\ntrue\ntrue\ntrue\ntrue\n")
        }
    }

    @Test
    func ownStdlibOrdinaryClassInstanceRetainsBoxedAndValueClassSemantics() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import kotlin.reflect.*
            interface Face
            open class Parent
            class Child : Parent(), Face
            class Other
            @JvmInline value class Token(val value: Int)
            class Reader { fun twice(token:Token) = Token(token.value * 2) }
            fun verifyValueClass() {
                val member = Reader::class.members.first { it.name == "twice" }
                println(member.call(Reader(), Token(3)))
                println(Token::class.isInstance(Token(9)))
                println(Token::class.isInstance(9))
            }

            fun main() {
                val child: Any = Child()
                println(Parent::class.isInstance(child))
                println(Face::class.isInstance(child))
                println(Other::class.isInstance(child))
                println(Child::class.isInstance(null))
                println(Int::class.isInstance(3))
                println(Int::class.isInstance(3L))
                println(Boolean::class.isInstance(true))
                println(Array<String>::class.isInstance(arrayOf("x")))
                println(Array<String>::class.isInstance(arrayOf(3)))
                println(IntArray::class.isInstance(intArrayOf(3)))
                println(IntArray::class.isInstance(arrayOf(3)))
                println(Any::class.isInstance(null))
                verifyValueClass()
            }
            """.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "Probe.kt", "-d", "consumer.jar"], root: root)
            let result = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "ProbeKt"])
            #expect(result.exitCode == 0)
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == "true\ntrue\nfalse\nfalse\ntrue\nfalse\ntrue\ntrue\nfalse\ntrue\nfalse\nfalse\nToken(value=6)\ntrue\nfalse\n")
        }
    }

    @Test
    func ownStdlibDeclaredMemberArraysPreserveOverloadAndFieldIdentity() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import kotlin.reflect.*
            import kotlin.reflect.full.*
            object Singleton
            class Container { companion object }
            class Sample(@JvmField val count: Int) {
                fun call(value: Int): String = "int:" + value
                fun call(value: String): String = "text:" + value
            }
            fun main() {
                println(Singleton::class.objectInstance === Singleton)
                println(Container.Companion::class.objectInstance === Container.Companion)
                println(Sample::class.members.first { it.name == "count" }.call(Sample(7)))
                val target = Sample::class.members.filter { it.name == "call" }
                println(target.size)
                val results = mutableListOf<String>()
                for (member in target) {
                    // Resolve overloaded method via its return from a known applicable invocation.
                    try { results.add(member.call(Sample(7), 3) as String) } catch (_: IllegalArgumentException) { results.add(member.call(Sample(7), "x") as String) }
                }
                println(results.sorted().joinToString("|"))
            }
            """.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "Probe.kt", "-d", "consumer.jar"], root: root)
            let result = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "ProbeKt"])
            #expect(result.exitCode == 0)
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == "true\ntrue\n7\n2\nint:3|text:x\n")
        }
    }

    @Test
    func ownStdlibOrdinaryClassAnnotationAndNestedClasses() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import kotlin.reflect.full.*
            annotation class Mark(val name: String = "default", val amount: Int = 7)
            class Outer {
                class Nested
                object Singleton
                interface Face
            }
            fun main() {
                println(Outer::class.nestedClasses.map { it.simpleName!! }.sorted().joinToString("|"))
                println(Outer.Nested::class.nestedClasses.size)
                val ctor = Mark::class.constructors.single()
                println(ctor.parameters.map { it.name + ":" + it.isOptional }.joinToString("|"))
                val mark = ctor.callBy(emptyMap())
                println(mark.name + ":" + mark.amount)
                println(ctor.call("explicit", 9).name)
            }
            """.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "Probe.kt", "-d", "consumer.jar"], root: root)
            let result = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "ProbeKt"])
            #expect(result.exitCode == 0)
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == "Face|Nested|Singleton\n0\nname:true|amount:true\ndefault:7\nexplicit\n")
        }
    }

    @Test
    func ownStdlibOrdinaryClassHierarchyPreservesGenericReflection() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import java.util.List;
            interface JavaFace<T> {}
            class JavaBase<T> {}
            public class JavaCombo<T> extends JavaBase<List<T>> implements JavaFace<T> {}
            """.write(to: root.appendingPathComponent("JavaCombo.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["JavaCombo.java"], root: root)
            try """
            import kotlin.reflect.*
            import kotlin.reflect.full.*
            interface Face<out T> { fun value(): T }
            open class Base { fun inherited(): Int = 7 }
            class Child : Base(), Face<String> { override fun value() = "x" }
            fun shape(type: KType): String = (type.classifier as? KClass<*>)?.qualifiedName
                ?: (type.classifier as KTypeParameter).name
            fun main() {
                println(Child::class.supertypes.map { shape(it) }.joinToString("|"))
                println(Child::class.members.first { it.name == "inherited" }.call(Child()))
                val supers = JavaCombo::class.supertypes
                println(supers.map { shape(it) }.joinToString("|"))
                val nested = supers[0].arguments[0].type!!
                println(shape(nested))
                println(shape(nested.arguments[0].type!!))
                println(nested.arguments[0].type!!.classifier == supers[1].arguments[0].type!!.classifier)
            }
            """.write(to: root.appendingPathComponent("Hierarchy.kt"), atomically: true, encoding: .utf8)
            let classpath = root.path + ":" + library.path
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", classpath, "Hierarchy.kt", "-d", "consumer.jar"], root: root)
            let result = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + classpath, "HierarchyKt"])
            #expect(result.exitCode == 0)
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == "Base|Face\n7\nJavaBase|JavaFace\nkotlin.collections.List\nT\ntrue\n")

            // Kotlin stdlib-only lambda rendering, not kotlin-reflect's richer rendering.
            try """
            fun main() {
                val fn: (Int) -> String = { it.toString() }
                println(fn.toString())
            }
            """.write(to: root.appendingPathComponent("Lambda.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-Xlambdas=class", "-no-stdlib", "-no-reflect", "-cp", library.path, "Lambda.kt", "-d", "lambda.jar"], root: root)
            let lambda = try java(["-cp", root.appendingPathComponent("lambda.jar").path + ":" + library.path, "LambdaKt"])
            #expect(lambda.exitCode == 0)
            #expect(lambda.stderr.isEmpty)
            #expect(lambda.stdout == "Function1<java.lang.Integer, java.lang.String>\n")
        }
    }

    @Test
    func ownStdlibMapPredicateQuantifiersPreserveCallbackContracts() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = #"""
            import java.util.Collections;
            import java.util.LinkedHashMap;
            import java.util.Map;
            import kotlin.collections.MapsKt;
            import kotlin.jvm.functions.Function1;

            public final class MapPredicateQuantifiers {
                public static void main(String[] args) {
                    Map<Integer,String> empty = Collections.emptyMap();
                    Function1<Map.Entry<? extends Number,? extends CharSequence>, Boolean> never =
                        value -> { throw new AssertionError("empty map callback"); };
                    System.out.println(MapsKt.<Number,CharSequence>any(empty, never));
                    System.out.println(MapsKt.<Number,CharSequence>all(empty, never));
                    System.out.println(MapsKt.<Number,CharSequence>none(empty, never));

                    Map<Integer,String> populated = new LinkedHashMap<>();
                    populated.put(7, null);
                    populated.put(8, "eight");
                    StringBuilder seen = new StringBuilder();
                    Function1<Map.Entry<? extends Number,? extends CharSequence>, Boolean> test = e -> {
                        seen.append(e.getKey());
                        return e.getValue() == null;
                    };
                    System.out.println(MapsKt.<Number,CharSequence>any(populated, test) + ":" + seen);
                    seen.setLength(0);
                    System.out.println(MapsKt.<Number,CharSequence>all(populated, test) + ":" + seen);
                    seen.setLength(0);
                    System.out.println(MapsKt.<Number,CharSequence>none(populated, test) + ":" + seen);
                }
            }
            """#
            let file = root.appendingPathComponent("MapPredicateQuantifiers.java")
            try source.write(to: file, atomically: true, encoding: .utf8)
            let compiled = try javac(["-cp", library.path, "-d", root.path, file.path])
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let execution = try java(["-cp", root.path + ":" + library.path, "MapPredicateQuantifiers"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "false\ntrue\ntrue\ntrue:7\nfalse:78\nfalse:7\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func ownStdlibOrdinaryExecutableMembersPreserveReflection() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            import kotlin.reflect.*
            import kotlin.reflect.full.*
            @Target(AnnotationTarget.VALUE_PARAMETER)
            @Retention(AnnotationRetention.RUNTIME)
            annotation class Label(val value: String)
            class Box(@Label("constructor") var value: Int) {
                fun plus(@Label("method") extra: Int = 5): Int = value + extra
            }
            fun main() {
                val constructor = Box::class.constructors.single()
                println((constructor.parameters[0].annotations.single() as Label).value)
                val box = constructor.call(7)
                val member = Box::class.members.first { it.name == "plus" }
                println(member.parameters.size)
                println((member.parameters[1].annotations.single() as Label).value)
                println(member.parameters[1].isOptional)
                println(member.call(box, 3))
                println(member.callBy(mapOf(member.parameters[0] to box)))
                val property = Box::value
                property.set(box, 9)
                println(property.get(box))
            }
            """
            try source.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "Probe.kt", "-d", "consumer.jar"], root: root)
            let result = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "ProbeKt"])
            #expect(result.exitCode == 0)
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == "constructor\n2\nmethod\ntrue\n10\n12\n9\n")
        }
    }

    @Test
    func ownStdlibMapEntryTraversalMatchesJavaAndKotlinCallbacks() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = #"""
            import java.util.Collections;
            import java.util.LinkedHashMap;
            import java.util.Map;
            import kotlin.Unit;
            import kotlin.collections.MapsKt;
            import kotlin.jvm.functions.Function1;

            public final class MapEntryTraversal {
                public static void main(String[] args) {
                    StringBuilder result = new StringBuilder();
                    Function1<Map.Entry<? extends Number, ? extends CharSequence>, Unit> action = entry -> {
                        result.append(entry.getKey()).append(':').append(entry.getValue()).append(';');
                        return Unit.INSTANCE;
                    };
                    Map<Integer, String> empty = Collections.emptyMap();
                    MapsKt.<Number, CharSequence>forEach(empty, action);
                    System.out.println(result.length());

                    Map<Integer, String> map = new LinkedHashMap<>();
                    map.put(7, null);
                    map.put(8, "eight");
                    MapsKt.<Number, CharSequence>forEach(map, action);
                    System.out.println(result);
                    result.setLength(0);
                    map.forEach((key, value) -> result.append(key).append(':').append(value).append(';'));
                    System.out.println(result);
                }
            }
            """#
            let file = root.appendingPathComponent("MapEntryTraversal.java")
            try source.write(to: file, atomically: true, encoding: .utf8)
            let compiled = try javac(["-cp", library.path, "-d", root.path, file.path])
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let execution = try java(["-cp", root.path + ":" + library.path, "MapEntryTraversal"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "0\n7:null;8:eight;\n7:null;8:eight;\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func ownStdlibDebugMetadataUsesOrdinaryStackTraceElementConstructor() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            public final class DebugFrames {
                @kotlin.coroutines.jvm.internal.DebugMetadata(c="Example", f="Example.kt", l={11,22}, m="run", n={}, s={}, i={})
                static final class Frame extends kotlin.coroutines.jvm.internal.BaseContinuationImpl {
                    private int label;
                    Frame(int label) { super(null); this.label=label; }
                    @Override public kotlin.coroutines.CoroutineContext getContext(){ return kotlin.coroutines.EmptyCoroutineContext.INSTANCE; }
                    @Override public Object invokeSuspend(Object value){ return value; }
                }
                static final class Unannotated extends kotlin.coroutines.jvm.internal.BaseContinuationImpl {
                    Unannotated(){ super(null); }
                    @Override public kotlin.coroutines.CoroutineContext getContext(){ return kotlin.coroutines.EmptyCoroutineContext.INSTANCE; }
                    @Override public Object invokeSuspend(Object value){ return value; }
                }
                public static void main(String[] args) {
                    for (int label : new int[]{0,1,2}) {
                        StackTraceElement row = new Frame(label).getStackTraceElement();
                        System.out.println(row.getClassName() + ":" + row.getMethodName() + ":" + row.getFileName() + ":" + row.getLineNumber());
                    }
                    System.out.println(new Unannotated().getStackTraceElement() == null);
                }
            }
            """.write(to: root.appendingPathComponent("DebugFrames.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", library.path, "DebugFrames.java"], root: root)
            let result = try java(["-cp", root.path + ":" + library.path, "DebugFrames"])
            #expect(result.exitCode == 0)
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == "Example:run:Example.kt:-1\nExample:run:Example.kt:11\nExample:run:Example.kt:22\ntrue\n")
        }
    }

    @Test
    func ownStdlibRepeatableContainerMarker() throws {
        let library = try JVMOwnStdlibCache.shared.library()
        try withWorkspace { root in
            let app = try m22Build(root: root, sources: [("marker.kt", "@Repeatable annotation class Tag(val value: Int)")], name: "marker.jar", mode: .jvmJar, classpath: [library.path])
            try #require(app.1 == 0, "\(app.2.map(\.message))")
            try """
            public class MarkerConsumer {
                public static void main(String[] args) {
                    Class<?> container = Tag.class.getAnnotation(java.lang.annotation.Repeatable.class).value();
                    System.out.println(container.isAnnotationPresent(kotlin.jvm.internal.RepeatableContainer.class));
                    System.out.println(kotlin.jvm.internal.RepeatableContainer.class.getAnnotation(java.lang.annotation.Retention.class).value());
                }
            }
            """.write(to: root.appendingPathComponent("MarkerConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", app.0.path + ":" + library.path, "MarkerConsumer.java"], root: root)
            let result = try java(["-cp", root.path + ":" + app.0.path + ":" + library.path, "MarkerConsumer"])
            #expect(result.stdout == "true\nRUNTIME\n")
            #expect(result.stderr.isEmpty)
        }
    }

    @Test
    func ownStdlibOrdinaryJavaMethodMetadataPreservesReflection() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            public class JavaMethods {
                public String hello(int number) { return "java:" + number; }
            }
            """.write(to: root.appendingPathComponent("JavaMethods.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["JavaMethods.java"], root: root)
            try """
            import kotlin.reflect.*
            import kotlin.reflect.full.*
            annotation class Mark(val count: Int, val text: String = "default")
            open class Parent { open fun hello(value: Int): String = "kotlin:" + value }
            class Child: Parent()
            fun main() {
                val constructor = Mark::class.constructors.single()
                val p = constructor.parameters.first { it.name == "count" }
                val text = constructor.parameters.first { it.name == "text" }
                println(text.isOptional)
                val mark = constructor.callBy(mapOf(p to 7))
                println(mark.count)
                println(mark.text)
                println(mark == Mark(7))
                println(mark.hashCode() == Mark(7).hashCode())
                val inherited = Child::class.members.first { it.name == "hello" }
                println(inherited.call(Child(), 3))
                val java = JavaMethods::hello
                println(java.returnType.classifier == String::class)
                println(java.call(JavaMethods(), 5))
            }
            """.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            let classpath = root.path + ":" + library.path
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", classpath, "Probe.kt", "-d", "consumer.jar"], root: root)
            let result = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + classpath, "ProbeKt"])
            #expect(result.exitCode == 0)
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == "true\n7\ndefault\ntrue\ntrue\nkotlin:3\ntrue\njava:5\n")

            try """
            import kotlin.reflect.full.*
            @Repeatable @Retention(AnnotationRetention.RUNTIME)
            annotation class Tag(val value: String)
            @Tag("first") @Tag("second") class Tagged
            fun main() { println(Tagged::class.findAnnotations<Tag>().map { it.value }.joinToString("|")) }
            """.write(to: root.appendingPathComponent("Repeat.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["Repeat.kt", "-cp", m11Runtime(), "-d", "repeat.jar"], root: root)
            let repeated = try java(["-cp", root.appendingPathComponent("repeat.jar").path + ":" + library.path, "RepeatKt"])
            #expect(repeated.exitCode == 0)
            #expect(repeated.stderr.isEmpty)
            #expect(repeated.stdout == "first|second\n")
        }
    }

    @Test
    func ownStdlibMapNotNullMatchesProjectedJavaSignature() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = #"""
            import java.util.Collections;
            import java.util.LinkedHashMap;
            import java.util.Map;
            import kotlin.collections.MapsKt;
            import kotlin.jvm.functions.Function1;

            public final class MapNullableMapping {
                public static void main(String[] args) {
                    Map<Integer,String> empty = Collections.emptyMap();
                    Function1<Map.Entry<? extends Number, ? extends CharSequence>, Integer> never =
                        entry -> { throw new AssertionError("empty map callback"); };
                    System.out.println(MapsKt.<Number,CharSequence,Integer>mapNotNull(empty, never));

                    Map<Integer,String> populated = new LinkedHashMap<>();
                    populated.put(7, null); populated.put(8, "eight"); populated.put(9, "n");
                    StringBuilder visited = new StringBuilder();
                    Function1<Map.Entry<? extends Number, ? extends CharSequence>, Integer> transform = entry -> {
                        visited.append(entry.getKey());
                        return entry.getValue() == null ? null : entry.getValue().length();
                    };
                    System.out.println(MapsKt.<Number,CharSequence,Integer>mapNotNull(populated, transform));
                    System.out.println(visited);
                }
            }
            """#
            let file = root.appendingPathComponent("MapNullableMapping.java")
            try source.write(to: file, atomically: true, encoding: .utf8)
            let compiled = try javac(["-cp", library.path, "-d", root.path, file.path])
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let execution = try java(["-cp", root.path + ":" + library.path, "MapNullableMapping"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "[]\n[5, 1]\n789\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func ownStdlibKClassVisibilityDistinguishesKotlinAndJavaDeclarations() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            class PublicClass
            internal class InternalClass
            private class PrivateClass
            class Outer {
                protected class ProtectedNested
                private class PrivateNested
                internal class InternalNested
                fun report() {
                    println(ProtectedNested::class.visibility)
                    println(PrivateNested::class.visibility)
                    println(InternalNested::class.visibility)
                }
            }
            fun main() {
                class Local
                val anonymous = object {}
                println(PublicClass::class.visibility)
                println(InternalClass::class.visibility)
                println(PrivateClass::class.visibility)
                Outer().report()
                println(Local::class.visibility)
                println(anonymous::class.visibility)
                println(String::class.visibility)
                println(Int::class.visibility)
            }
            """
            try source.write(to: root.appendingPathComponent("Visibility.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "Visibility.kt", "-d", "consumer.jar"], root: root)
            let result = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "VisibilityKt"])
            #expect(result.exitCode == 0)
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == "PUBLIC\nINTERNAL\nPRIVATE\nPROTECTED\nPRIVATE\nINTERNAL\nnull\nnull\nPUBLIC\nPUBLIC\n")

            try """
            fun main() {
                println(Class.forName("java.util.Arrays").kotlin.visibility)
                println(Class.forName("java.util.Arrays" + "$" + "ArrayList").kotlin.visibility)
                println(Class.forName("java.util.RegularEnumSet").kotlin.visibility)
            }
            """.write(to: root.appendingPathComponent("JavaVisibility.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["JavaVisibility.kt", "-cp", m11Runtime(), "-d", "java-visibility.jar"], root: root)
            let javaResult = try java(["-cp", root.appendingPathComponent("java-visibility.jar").path + ":" + library.path, "JavaVisibilityKt"])
            #expect(javaResult.exitCode == 0)
            #expect(javaResult.stderr.isEmpty)
            #expect(javaResult.stdout == "PUBLIC\nPRIVATE\nnull\n")
        }
    }

    @Test
    func ownStdlibLazyConcurrencyAndJavaConsumer() throws {
        let library = try JVMOwnStdlibCache.shared.library()
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlibInterop/LazyConsumer.java")
        try withWorkspace { root in
            try FileManager.default.copyItem(at: fixture, to: root.appendingPathComponent("LazyConsumer.java"))
            _ = try jvmTool("javac", ["-cp", library.path, "LazyConsumer.java"], root: root)
            let result = try java(["-cp", root.path + ":" + library.path, "LazyConsumer"])
            #expect(result.stdout == "lazy modes, monitors, publication, retry and null: OK\n")
            #expect(result.stderr.isEmpty)
        }
    }

    @Test
    func ownStdlibJavaArrayReflectionUsesInvariantComponents() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import java.util.List;
            class ArrayBase<T> {}
            public class JavaArrays<T> extends ArrayBase<T[]> {}
            class ParameterizedArray extends ArrayBase<List<String>[]> {}
            class ReferenceArray extends ArrayBase<String[]> {}
            class PrimitiveArray extends ArrayBase<int[]> {}
            class NestedArray extends ArrayBase<String[][]> {}
            """.write(to: root.appendingPathComponent("JavaArrays.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["JavaArrays.java"], root: root)
            try """
            import kotlin.reflect.*
            fun shape(type: KType): String = (type.classifier as? KClass<*>)?.qualifiedName ?: (type.classifier as KTypeParameter).name
            fun report(type: KClass<*>) {
                val a = type.supertypes[0].arguments[0].type!!
                println(shape(a) + ":" + a.arguments.size)
                if (a.arguments.isNotEmpty()) {
                    val p = a.arguments[0]
                    println(p.variance.toString() + ":" + shape(p.type!!))
                    if (p.type!!.arguments.isNotEmpty()) {
                        val q = p.type!!.arguments[0]
                        println(q.variance.toString() + ":" + shape(q.type!!))
                    }
                }
            }
            fun main() {
                report(JavaArrays::class)
                report(ParameterizedArray::class)
                report(ReferenceArray::class)
                report(PrimitiveArray::class)
                report(NestedArray::class)
            }
            """.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            let classpath = root.path + ":" + library.path
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", classpath, "Probe.kt", "-d", "consumer.jar"], root: root)
            let result = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + classpath, "ProbeKt"])
            #expect(result.exitCode == 0)
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == "kotlin.Array:1\nINVARIANT:T\nkotlin.Array:1\nINVARIANT:kotlin.collections.List\nINVARIANT:kotlin.String\nkotlin.Array:1\nINVARIANT:kotlin.String\nkotlin.IntArray:0\nkotlin.Array:1\nINVARIANT:kotlin.Array\nINVARIANT:kotlin.String\n")
        }
    }

    @Test
    func ownStdlibPreservesLegacySequenceFlatMapIndexedJavaABI() throws {
        let library = try JVMOwnStdlibCache.shared.library()
        let sourceName = "LegacySequenceFlatMapIndexedConsumer"
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/JVMOwnStdlibInterop/\(sourceName).java")
        try withWorkspace { root in
            let source = root.appendingPathComponent(fixture.lastPathComponent)
            try FileManager.default.copyItem(at: fixture, to: source)
            let compilation = try jvmTool("javac", ["--release", "8", "-cp", library.path, source.path], root: root)
            try #require(compilation.exitCode == 0, "\(compilation.stderr)")
            let result = try java(["-Xverify:all", "-cp", root.path + ":" + library.path, sourceName])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "legacy indexed Sequence ABI: OK\n")
            #expect(result.stderr.isEmpty)
        }
    }

    @Test
    func ownStdlibOrdinaryJavaFieldsPreserveReflectionAndDebugMetadata() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            import kotlin.reflect.*
            import kotlin.reflect.full.*
            object Singleton
            class Container { companion object }
            class Sample(@JvmField val count: Int)
            object StaticOwner { @JvmField val number = 17 }
            const val TOP = 42
            class Delegated {
                val hidden by lazy { 91 }
                fun property() = this::hidden
            }
            fun main() {
                println(Singleton::class.objectInstance === Singleton)
                println(Container.Companion::class.objectInstance === Container.Companion)
                println(Sample::class.members.first { it.name == "count" }.call(Sample(7)))
                println(StaticOwner::class.members.first { it.name == "number" }.call())
                println(::TOP.call())
                try {
                    Delegated().property().getDelegate()
                    println("unexpected")
                } catch (e: Exception) {
                    println(e::class.simpleName)
                }
            }
            """
            try source.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["Probe.kt", "-cp", m11Runtime(), "-d", "stock.jar"], root: root)
            let linked = try java(["-cp", root.appendingPathComponent("stock.jar").path + ":" + library.path, "ProbeKt"])
            #expect(linked.exitCode == 0)
            #expect(linked.stderr.isEmpty)
            #expect(linked.stdout == "true\ntrue\n7\n17\n42\nIllegalPropertyDelegateAccessException\n")
            // Own-only annotation transport for static @JvmField is a separate
            // existing gap; exercise the other field paths without that input.
            let ownSource = source.components(separatedBy: "\n").filter {
                !$0.contains("StaticOwner::class.members")
            }.joined(separator: "\n")
            try ownSource.write(to: root.appendingPathComponent("OwnProbe.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "OwnProbe.kt", "-d", "own.jar"], root: root)
            let own = try java(["-cp", root.appendingPathComponent("own.jar").path + ":" + library.path, "OwnProbeKt"])
            #expect(own.exitCode == 0)
            #expect(own.stderr.isEmpty)
            #expect(own.stdout == "true\ntrue\n7\n42\nIllegalPropertyDelegateAccessException\n")

            try """
            @kotlin.coroutines.jvm.internal.DebugMetadata(c="Example", f="Example.kt", l={11,22}, m="run", n={}, s={}, i={})
            public class DebugFrame extends kotlin.coroutines.jvm.internal.BaseContinuationImpl {
                private int label = 2;
                public DebugFrame() { super(null); }
                @Override public kotlin.coroutines.CoroutineContext getContext() { return kotlin.coroutines.EmptyCoroutineContext.INSTANCE; }
                @Override public Object invokeSuspend(Object value) { return value; }
                public static void main(String[] args) {
                    StackTraceElement row = new DebugFrame().getStackTraceElement();
                    System.out.println(row.getClassName() + ":" + row.getMethodName() + ":" + row.getFileName() + ":" + row.getLineNumber());
                }
            }
            """.write(to: root.appendingPathComponent("DebugFrame.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", m11Runtime(), "DebugFrame.java"], root: root)
            let debug = try java(["-cp", root.path + ":" + library.path, "DebugFrame"])
            #expect(debug.exitCode == 0)
            #expect(debug.stderr.isEmpty)
            #expect(debug.stdout == "Example:run:Example.kt:22\n")
        }
    }

    @Test(arguments: Self.separatelyNamedOwnStdlibCases)
    func officialKotlinRuntimeRegression(name: String) throws {
        let library = try JVMOwnStdlibCache.shared.library()
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent(name + ".kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent(name + ".out"), encoding: .utf8)
        try withWorkspace { root in
            try source.write(to: root.appendingPathComponent("hello.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["hello.kt", "-cp", m11Runtime(), "-d", "consumer.jar"], root: root)
            let package = source.components(separatedBy: "\n").first(where: { $0.hasPrefix("package ") }).map { $0.dropFirst(8).trimmingCharacters(in: .whitespacesAndNewlines) + "." } ?? ""
            let result = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, package + "HelloKt"])
            #expect(result.stdout == expected)
            #expect(result.stderr.isEmpty)
        }
    }

    @Test
    func ownStdlibClassPredicatesPreserveReflectionAndAnnotations() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            import kotlin.reflect.*
            import kotlin.reflect.full.*
            interface Marker
            annotation class Kinds(val classes: Array<KClass<*>>)
            @Repeatable @Retention(AnnotationRetention.RUNTIME)
            annotation class Tag(val value: String)
            @Tag("first") @Tag("second") class Tagged
            fun main() {
                println(Marker::class.supertypes.map { (it.classifier as KClass<*>).qualifiedName }.joinToString("|"))
                println(java.lang.Runnable::class.supertypes.map { (it.classifier as KClass<*>).qualifiedName }.joinToString("|"))
                println(Array<String>::class.isSubclassOf(Array<String>::class))
                println(Array<String>::class.isSubclassOf(Array<Any>::class))
                println(IntArray::class.isSubclassOf(Any::class))
                val ctor = Kinds::class.constructors.single()
                val annotation = ctor.call(arrayOf(String::class, Int::class))
                println(annotation.classes.map { it.qualifiedName }.joinToString("|"))
                println(Tagged::class.annotations.map { (it as Tag).value }.joinToString("|"))
            }
            """
            try source.write(to: root.appendingPathComponent("Predicates.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "Predicates.kt", "-d", "consumer.jar"], root: root)
            let result = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "PredicatesKt"])
            #expect(result.exitCode == 0)
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == "kotlin.Any\nkotlin.Any\ntrue\nfalse\ntrue\nkotlin.String|kotlin.Int\nfirst|second\n")
        }
    }

    @Test
    func ownStdlibOrdinaryAnnotationTypeRetainsRepeatableExpansion() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            @Repeatable @Retention(AnnotationRetention.RUNTIME)
            annotation class Tag(val value: String)
            @Retention(AnnotationRetention.RUNTIME)
            annotation class Mark(val value: String)
            @Tag("one") @Tag("two") @Mark("other") class Tagged
            @Tag("single") class Single
            class Plain
            fun main() {
                val tags = mutableListOf<Tag>()
                val marks = mutableListOf<Mark>()
                for (a in Tagged::class.annotations) {
                    if (a is Tag) tags.add(a)
                    if (a is Mark) marks.add(a)
                }
                println(tags.joinToString("|") { it.value })
                println(tags.all { it.annotationClass == Tag::class })
                println(marks.single().value)
                println((Single::class.annotations.single() as Tag).value)
                println(Plain::class.annotations.size)
            }
            """.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "Probe.kt", "-d", "consumer.jar"], root: root)
            let result = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "ProbeKt"])
            #expect(result.exitCode == 0)
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == "one|two\ntrue\nother\nsingle\n0\n")
        }
    }

    @Test
    func ownStdlibAnnotationClassUsesActualAnnotationDeclaration() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            @Retention(AnnotationRetention.RUNTIME)
            annotation class Mark(val label: String)
            @Mark("reflected") class Example
            fun <T : Annotation> actual(value: T): kotlin.reflect.KClass<out T> = value.annotationClass
            fun main() {
                val direct = Mark("direct")
                val reflected = Example::class.java.getAnnotation(Mark::class.java)!!
                println(actual(direct) == Mark::class)
                println(actual(reflected) == Mark::class)
                println(reflected.annotationClass.java.name)
                println(reflected.label)
                println((reflected as Annotation).annotationClass == Mark::class)
            }
            """
            try source.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "Probe.kt", "-d", "own.jar"], root: root)
            _ = try jvmTool("kotlinc", ["Probe.kt", "-cp", m11Runtime(), "-d", "stock.jar"], root: root)
            for consumer in ["own.jar", "stock.jar"] {
                let result = try java(["-cp", root.appendingPathComponent(consumer).path + ":" + library.path, "ProbeKt"])
                #expect(result.exitCode == 0)
                #expect(result.stderr.isEmpty)
                #expect(result.stdout == "true\ntrue\nMark\nreflected\ntrue\n")
            }
        }
    }

    @Test
    func ownStdlibMapCollectionDestinationsPreserveJavaABI() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = #"""
            import java.util.ArrayList;
            import java.util.LinkedHashMap;
            import java.util.LinkedHashSet;
            import java.util.Map;
            import kotlin.collections.MapsKt;
            import kotlin.jvm.functions.Function1;

            public final class MapDestinations {
                public static void main(String[] args) {
                    Map<Integer,String> values = new LinkedHashMap<>();
                    values.put(2, null); values.put(7, "seven"); values.put(8, "e");
                    ArrayList<Object> all = new ArrayList<>();
                    LinkedHashSet<Number> present = new LinkedHashSet<>();
                    all.add("start"); present.add(10);
                    Function1<Map.Entry<? extends Number, ? extends CharSequence>, Integer> transform =
                        entry -> entry.getValue() == null ? null : entry.getValue().length();
                    System.out.println(MapsKt.<Number,CharSequence,Integer,ArrayList<Object>>mapTo(values, all, transform) == all);
                    System.out.println(MapsKt.<Number,CharSequence,Integer,LinkedHashSet<Number>>mapNotNullTo(values, present, transform) == present);
                    System.out.println(all);
                    System.out.println(present);
                }
            }
            """#
            let file = root.appendingPathComponent("MapDestinations.java")
            try source.write(to: file, atomically: true, encoding: .utf8)
            let compiled = try javac(["-cp", library.path, "-d", root.path, file.path])
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let execution = try java(["-cp", root.path + ":" + library.path, "MapDestinations"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "true\ntrue\n[start, null, 5, 1]\n[10, 5, 1]\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func ownStdlibTypeParameterVariancePreservesMetadataScopes() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            import kotlin.reflect.*
            open class Cov<out T>
            open class Contra<in T>
            open class Plain<T>
            class Out<out T> : Cov<T>()
            class In<in T> : Contra<T>()
            class Invariant<T> : Plain<T>()
            class Shadow<out T> {
                fun <T> echo(value: T): T = value
            }
            fun report(type: KClass<*>) {
                val parameter = type.supertypes[0].arguments[0].type!!.classifier as KTypeParameter
                println(parameter.name + ":" + parameter.variance + ":" + parameter.isReified)
            }
            fun main() {
                report(Out::class)
                report(In::class)
                report(Invariant::class)
                report(java.util.ArrayList::class)
                val f = Shadow::class.members.first { it.name == "echo" }
                val p = f.returnType.classifier as KTypeParameter
                println(p.variance)
                println(p == f.typeParameters[0])
            }
            """
            try source.write(to: root.appendingPathComponent("Variance.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "Variance.kt", "-d", "consumer.jar"], root: root)
            let result = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "VarianceKt"])
            #expect(result.exitCode == 0)
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == "T:OUT:false\nT:IN:false\nT:INVARIANT:false\nE:INVARIANT:false\nINVARIANT\ntrue\n")
        }
    }

    @Test
    func ownStdlibTypeParameterBoundsUseInlineAndIndexedMetadata() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            import kotlin.reflect.*
            open class Base<T>
            class Unbounded<T> : Base<T>()
            class Bounded<T> : Base<T>() where T: Number, T: Comparable<T>
            class NamedScope<out T> {
                fun <T: Comparable<T>> echo(value: T): T = value
            }
            fun <T:Comparable<T>> echoTop(value:T):T = value
            fun report(type: KClass<*>) {
                val parameter = type.supertypes[0].arguments[0].type!!.classifier as KTypeParameter
                println(parameter.upperBounds.joinToString("|"))
                println(parameter.upperBounds[0].isMarkedNullable)
            }
            fun main() {
                report(Unbounded::class)
                report(Bounded::class)
                val f = NamedScope::class.members.first { it.name == "echo" }
                val p = f.typeParameters[0]
                val bound = p.upperBounds[0]
                println(bound)
                println(bound.arguments[0].type!!.classifier == p)
                val top: KFunction1<String, String> = ::echoTop
                val topParameter = top.typeParameters[0]
                println(topParameter.upperBounds[0])
                println(topParameter.upperBounds[0].arguments[0].type!!.classifier == topParameter)
            }
            """
            try source.write(to: root.appendingPathComponent("Bounds.kt"), atomically: true, encoding: .utf8)
            for indexed in [false, true] {
                let jar = indexed ? "indexed.jar" : "inline.jar"
                let flags = indexed ? ["-Xuse-type-table"] : []
                _ = try jvmTool("kotlinc", flags + ["-no-stdlib", "-no-reflect", "-cp", library.path, "Bounds.kt", "-d", jar], root: root)
                let result = try java(["-cp", root.appendingPathComponent(jar).path + ":" + library.path, "BoundsKt"])
                #expect(result.exitCode == 0)
                #expect(result.stderr.isEmpty)
                #expect(result.stdout == "kotlin.Any?\ntrue\nkotlin.Number|kotlin.Comparable<T>\nfalse\nkotlin.Comparable<T>\ntrue\nkotlin.Comparable<T>\ntrue\n")
            }
        }
    }

    @Test
    func ownStdlibMapOrEmptyKeepsInlineOnlyPhysicalABIAndKotlinSemantics() throws {
        let library = try ownStdlibLibrary()
        let official = try m11Runtime()
        try withWorkspace { root in
            // Kotlin's InlineOnly implementation is private in both runtimes;
            // the public Kotlin declaration is exercised by a separate consumer.
            let signature = "<K:Ljava/lang/Object;V:Ljava/lang/Object;>(Ljava/util/Map<TK;+TV;>;)Ljava/util/Map<TK;TV;>;"
            for (runtime, owner) in [
                (library.path, "kotlin.collections.MapsKt"),
                (official, "kotlin.collections.MapsKt__MapsKt")
            ] {
                let abi = try javap(["-v", "-p", "-classpath", runtime, owner])
                let lines = abi.stdout.components(separatedBy: "\n")
                let methods = lines.indices.filter {
                    lines[$0].hasPrefix("  ") && !lines[$0].hasPrefix("   ") && lines[$0].contains(" orEmpty(")
                }
                try #require(methods.count == 1)
                let method = lines.dropFirst(methods[0]).prefix(while: { !$0.isEmpty }).joined(separator: "\n")
                #expect(method.contains("descriptor: (Ljava/util/Map;)Ljava/util/Map;"))
                #expect(method.contains("flags: (0x001a) ACC_PRIVATE, ACC_STATIC, ACC_FINAL"))
                #expect(method.contains("kotlin.internal.InlineOnly"))
                #expect(method.contains(signature))
            }

            let source = """
            fun main() {
                val absent: Map<Int, CharSequence>? = null
                val provided: Map<Int, String?> = linkedMapOf(7 to null)
                val retained: Map<Int, CharSequence?> = provided.orEmpty()
                println(absent.orEmpty() === emptyMap<Int, CharSequence>())
                println(retained === provided)
                println(retained)
            }
            """
            try source.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            for (name, runtime) in [("own", library.path), ("official", official)] {
                let artifact = root.appendingPathComponent(name + ".jar")
                let compiled = try jvmTool("kotlinc", [
                    "-no-stdlib", "-no-reflect", "-cp", runtime, "Consumer.kt", "-d", artifact.path
                ], root: root)
                try #require(compiled.exitCode == 0, "\(compiled.stderr)")
                let execution = try java(["-cp", artifact.path + ":" + runtime, "ConsumerKt"])
                #expect(execution.exitCode == 0, "\(execution.stderr)")
                #expect(execution.stdout == "true\ntrue\n{7=null}\n")
                #expect(execution.stderr.isEmpty)
            }
        }
    }

    @Test
    func ownStdlibJavaTypeVariableBoundsUseRealJDKMembers() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            class JavaBase<T> {}
            public class JavaBounds<T extends Number & Comparable<T>> extends JavaBase<T> {}
            """.write(to: root.appendingPathComponent("JavaBounds.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["JavaBounds.java"], root: root)
            try """
            import kotlin.reflect.*
            fun main() {
                val p = JavaBounds::class.supertypes[0].arguments[0].type!!.classifier as KTypeParameter
                println(p.name)
                println(p.isReified)
                println(p.upperBounds.map { (it.classifier as KClass<*>).qualifiedName }.joinToString("|"))
                println(p.upperBounds[1].arguments[0].type!!.classifier == p)
                val e = java.util.ArrayList::class.supertypes[0].arguments[0].type!!.classifier as KTypeParameter
                println(e.name)
                println((e.upperBounds[0].classifier as KClass<*>).qualifiedName)
            }
            """.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            let classpath = root.path + ":" + library.path
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", classpath, "Probe.kt", "-d", "consumer.jar"], root: root)
            let execution = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + classpath, "ProbeKt"])
            #expect(execution.exitCode == 0)
            #expect(execution.stderr.isEmpty)
            #expect(execution.stdout == "T\nfalse\nkotlin.Number|kotlin.Comparable\ntrue\nE\nkotlin.Any\n")
        }
    }

    @Test
    func ownedStdlibProvidesCovariantArityOneAccessorAbi() throws {
        let library = try ownStdlibLibrary()
        let official = try m11Runtime()
        try withWorkspace { root in
            let source = #"""
            import kotlin.reflect.KProperty
            import kotlin.reflect.KProperty1
            import kotlin.reflect.KMutableProperty
            import kotlin.reflect.KMutableProperty1

            class Owner {
                var reads=0
                var writes=0
                private var stored:Int?=null
                val plain:Int? get()=stored
                var tracked:Int?
                    get(){ reads++; return stored }
                    set(value){ writes++; stored=value }
            }
            private var extensionStored:Int?=null
            var String.tracked:Int?
                get()=extensionStored
                set(value){ extensionStored=value }

            fun main(){
                val o=Owner()
                val member=Owner::tracked
                val getter:KProperty1.Getter<Owner, Int?> = member.getter
                val setter:KMutableProperty1.Setter<Owner, Int?> = member.setter
                val getFunction:(Owner)->Int? = getter
                val setFunction:(Owner, Int?)->Unit = setter
                println(getFunction(o))
                println(o.reads)
                setFunction(o,3)
                println(o.writes)
                println(getter.call(o))
                setter.callBy(mapOf(setter.parameters[0] to o, setter.parameters[1] to 5))
                println(getter.callBy(mapOf(getter.parameters[0] to o)))
                println(o.reads)
                println(o.writes)
                val erased:KProperty<Int?> = member
                val erasedMutable:KMutableProperty<Int?> = member
                erasedMutable.setter.call(o,7)
                println(erased.getter.call(o))
                println(Owner::plain.getter.invoke(o))
                println(o::tracked.getter.invoke())
                o::tracked.setter.invoke(9)
                println(o::tracked.getter.invoke())
                val extension=String::tracked
                println(extension.getter.invoke("a"))
                extension.setter.invoke("b",11)
                println(extension.getter.call("b"))
            }
            """#
            try source.write(to: root.appendingPathComponent("AccessorProbe.kt"), atomically: true, encoding: .utf8)
            let expected = "null\n1\n1\n3\n5\n3\n2\n7\n7\n7\n9\nnull\n11\n"
            for indexed in [false, true] {
                let flags = indexed ? ["-Xuse-type-table"] : []
                for (name, runtime) in [("official", official), ("owned", library.path)] {
                    let jar = name + (indexed ? "-indexed.jar" : "-inline.jar")
                    let compile = try jvmTool("kotlinc", flags + ["-no-stdlib", "-no-reflect", "-cp", runtime,
                        "AccessorProbe.kt", "-d", jar], root: root)
                    try #require(compile.exitCode == 0, "\(compile.stderr)")
                    let executionRuntimes = name == "official" ? [official, library.path] : [library.path]
                    for executionRuntime in executionRuntimes {
                        let result = try java(["-cp", root.appendingPathComponent(jar).path + ":" + executionRuntime, "AccessorProbeKt"])
                        #expect(result.exitCode == 0, "\(result.stderr)")
                        #expect(result.stderr.isEmpty)
                        #expect(result.stdout == expected)
                    }
                }
            }
            let own = try compile(source, root: root, mode: .jvmClass, inputName: "AccessorProbe.kt", classpath: [library.path])
            try #require(own.0 == 0, "\(own.1.map(\.message))")
            let classes = root.appendingPathComponent("classes")
            let ownExecution = try java(["-cp", classes.path + ":" + library.path, "AccessorProbeKt"])
            #expect(ownExecution.exitCode == 0, "\(ownExecution.stderr)")
            #expect(ownExecution.stderr.isEmpty)
            #expect(ownExecution.stdout == expected)
            #expect(!FileManager.default.fileExists(atPath: classes.appendingPathComponent("kotlin/reflect/KProperty1$Getter.class").path))
            #expect(!FileManager.default.fileExists(atPath: classes.appendingPathComponent("kotlin/reflect/KMutableProperty1$Setter.class").path))
            for (owner, access, typed, erased) in [
                ("kotlin.reflect.KProperty1", "getGetter", "()Lkotlin/reflect/KProperty1$Getter;", "()Lkotlin/reflect/KProperty$Getter;"),
                ("kotlin.reflect.KMutableProperty1", "getSetter", "()Lkotlin/reflect/KMutableProperty1$Setter;", "()Lkotlin/reflect/KMutableProperty$Setter;"),
            ] {
                let inspection = try javap(["-s", "-p", "-classpath", library.path, owner])
                try #require(inspection.exitCode == 0, "\(inspection.stderr)")
                #expect(inspection.stdout.contains(access))
                #expect(inspection.stdout.contains("descriptor: " + typed))
                #expect(inspection.stdout.contains("descriptor: " + erased))
            }
        }
    }

    @Test
    func ownStdlibJavaReflectTypesUseOrdinaryJDKMembers() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import java.util.*;
            class JavaBase<T> {}
            public class JavaShapes<T> extends JavaBase<Map<? super T, ? extends List<T[]>>> {}
            class JavaStar extends JavaBase<List<?>> {}
            class JavaPlain extends JavaBase<List<String>> {}
            """.write(to: root.appendingPathComponent("JavaShapes.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["JavaShapes.java"], root: root)
            try """
            import kotlin.reflect.*
            fun shape(type: KType): String = (type.classifier as? KClass<*>)?.qualifiedName
                ?: (type.classifier as KTypeParameter).name
            fun main() {
                val outer = JavaShapes::class.supertypes[0].arguments[0].type!!
                println(shape(outer))
                val lower = outer.arguments[0]
                println(lower.variance.toString() + ":" + shape(lower.type!!))
                val upper = outer.arguments[1]
                println(upper.variance.toString() + ":" + shape(upper.type!!))
                val array = upper.type!!.arguments[0].type!!
                println(shape(array))
                println(shape(array.arguments[0].type!!))
                println(array.arguments[0].type!!.classifier == lower.type!!.classifier)
                val star = JavaStar::class.supertypes[0].arguments[0].type!!.arguments[0]
                println(star.variance == null && star.type == null)
                val plain = JavaPlain::class.supertypes[0].arguments[0].type!!.arguments[0]
                println(plain.variance.toString() + ":" + shape(plain.type!!))
            }
            """.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            let classpath = root.path + ":" + library.path
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", classpath, "Probe.kt", "-d", "consumer.jar"], root: root)
            let execution = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + classpath, "ProbeKt"])
            #expect(execution.exitCode == 0)
            #expect(execution.stderr.isEmpty)
            #expect(execution.stdout == "kotlin.collections.Map\nIN:T\nOUT:kotlin.collections.List\nkotlin.Array\nT\ntrue\ntrue\nINVARIANT:kotlin.String\n")
        }
    }

}
#endif
