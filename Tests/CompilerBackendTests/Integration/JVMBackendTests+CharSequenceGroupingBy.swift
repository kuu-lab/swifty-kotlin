#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func charSequenceGroupingByCapturesSourceLazily(mode: EmitMode) throws {
        let ownStdlib = try ownStdlibLibrary()
        let runtime = try m11Runtime().components(separatedBy: ":")
        try withWorkspace { root in
            let consumer = """
                package textgroup
                fun <K> grouping(values:CharSequence,selector:(Char)->K):Grouping<Char,K> = values.groupingBy(selector)
                """
            let oracle = """
                import textgroup.*
                class Tracked(var value:String):CharSequence{
                    val trace=mutableListOf<String>()
                    override val length:Int get(){trace.add("length");return value.length}
                    override fun get(index:Int):Char{trace.add("get:$index");return value[index]}
                    override fun subSequence(startIndex:Int,endIndex:Int):CharSequence=error("subSequence")
                    override fun toString():String=error("toString")
                }
                fun main(){
                    val x=Tracked("ab")
                    try{
                        val g=grouping(x){v->x.trace.add("key:$v");if(v=='a')null else v}
                        println("created:"+x.trace)
                        x.value="aba"
                        val first=g.sourceIterator()
                        println("iterator-created:"+x.trace)
                        val a=first.next()
                        println("first:$a:${x.trace}")
                        println("key:${g.keyOf(a)}:${x.trace}")
                        x.trace.clear()
                        println("count:${g.eachCount()}:${x.trace}")
                        x.value="bb"
                        x.trace.clear()
                        println("repeat:${g.eachCount()}:${x.trace}")
                        x.value=""
                        x.trace.clear()
                        println("empty:${g.eachCount()}:${x.trace}")
                    }catch(e:NoSuchMethodError){println("missing")}
                }
                """
            let negative = """
                package textgroup
                fun invalid(values:CharSequence):Int { values.groupingBy { return 42 }; return 0 }
                """
            let expected = "created:[]\niterator-created:[]\nfirst:a:[get:0]\nkey:null:[get:0, key:a]\ncount:{null=2, b=1}:[length, get:0, key:a, length, get:1, key:b, length, get:2, key:a, length]\nrepeat:{b=2}:[length, get:0, key:b, length, get:1, key:b, length]\nempty:{}:[length]\n"

            try consumer.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            try oracle.write(to: root.appendingPathComponent("Oracle.kt"), atomically: true, encoding: .utf8)
            let reference = root.appendingPathComponent("reference.jar")
            let referenceBuild = try jvmTool("kotlinc", ["-Xno-inline", "Consumer.kt", "-cp", runtime.joined(separator: ":"), "-d", reference.path], root: root)
            try #require(referenceBuild.exitCode == 0, "\(referenceBuild.stderr)")
            let app = root.appendingPathComponent("oracle.jar")
            let oracleBuild = try jvmTool("kotlinc", ["Oracle.kt", "-cp", reference.path, "-d", app.path], root: root)
            try #require(oracleBuild.exitCode == 0, "\(oracleBuild.stderr)")
            for classpath in [runtime, [ownStdlib.path]] {
                let result = try java(["-Xverify:all", "-cp", ([reference.path, app.path] + classpath).joined(separator: ":"), "OracleKt"])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout == expected)
                #expect(result.stderr.isEmpty)
            }
            let provider = try jvmTool("javap", ["-p", "-s", "-classpath", ownStdlib.path, "kotlin.text.StringsKt"], root: root)
            try #require(provider.exitCode == 0, "\(provider.stderr)")
            #expect(provider.stdout.contains("groupingBy(java.lang.CharSequence, kotlin.jvm.functions.Function1<? super java.lang.Character, ? extends K>)"))
            #expect(provider.stdout.contains("(Ljava/lang/CharSequence;Lkotlin/jvm/functions/Function1;)Lkotlin/collections/Grouping;"))
            for (index, classpath) in [runtime, [ownStdlib.path]].enumerated() {
                let extensionName = mode == .jvmJar ? ".jar" : ""
                let (generated, exit, diagnostics) = try m22Build(root: root,
                    sources: [("Consumer.kt", consumer)], name: "char-grouping-\(index)" + extensionName, mode: mode, classpath: classpath)
                try #require(exit == 0, "\(diagnostics.map(\.message))")
                let cp = [generated.path, app.path, ownStdlib.path].joined(separator: ":")
                let result = try java(["-Xverify:all", "-cp", cp, "OracleKt"])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout == expected)
                #expect(result.stderr.isEmpty)
                let (_, invalidExit, invalidDiagnostics) = try m22Build(root: root,
                    sources: [("Negative.kt", negative)], name: "char-grouping-invalid-\(index)" + extensionName, mode: mode, classpath: classpath)
                #expect(invalidExit != 0)
                #expect(invalidDiagnostics.contains { $0.message.contains("cannot cross a non-inline, crossinline, or noinline lambda boundary") })
            }
        }
    }
}
#endif
