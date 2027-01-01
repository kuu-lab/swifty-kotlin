#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func iterableFlatMapSequenceUsesDistinctOrdinaryOverload(mode: EmitMode) throws {
        let ownStdlib = try ownStdlibLibrary()
        let runtime = try m11Runtime().components(separatedBy: ":")
        try withWorkspace { root in
            let consumer = """
                package flatconsumer
                fun <T,R> fromSequence(values:Iterable<T>,transform:(T)->Sequence<R>):List<R> = values.flatMap(transform)
                fun <T,R> fromIterable(values:Iterable<T>,transform:(T)->Iterable<R>):List<R> = values.flatMap(transform)
                fun sequenceLiteral(values:Iterable<Int>):List<Int> = values.flatMap { sequenceOf(it, -it) }
                fun iterableLiteral(values:Iterable<Int>):List<Int> = values.flatMap { listOf(it, -it) }
                """
            let oracle = """
                import flatconsumer.*
                fun main(){
                    val trace=mutableListOf<String>()
                    val source=object:Iterable<String?>{
                        override fun iterator():Iterator<String?>{
                            trace.add("outer")
                            val cursor=listOf(null,"a","b").iterator()
                            return object:Iterator<String?> {
                                override fun hasNext():Boolean{trace.add("hasOuter");return cursor.hasNext()}
                                override fun next():String?{val value=cursor.next();trace.add("nextOuter:$value");return value}
                            }
                        }
                    }
                    try{
                        val result=fromSequence(source){v->
                            trace.add("transform:$v")
                            Sequence{
                                trace.add("inner:$v")
                                val cursor=if(v=="a") emptyList<String?>().iterator() else listOf(v,v).iterator()
                                object:Iterator<String?>{
                                    override fun hasNext():Boolean{trace.add("hasInner:$v");return cursor.hasNext()}
                                    override fun next():String?{val x=cursor.next();trace.add("nextInner:$x");return x}
                                }
                            }
                        }
                        println("sequence:$result:$trace")
                        println("empty:"+fromSequence(emptyList<Int>()){error("must not evaluate");emptySequence<Int>()})
                        println("literal:"+sequenceLiteral(listOf(2,3)))
                    }catch(e:NoSuchMethodError){println("sequence:missing")}
                    println("iterable:"+fromIterable(listOf(2,3)){listOf(it,-it)})
                    println("iterableLiteral:"+iterableLiteral(listOf(2,3)))
                    try{
                        fromSequence(listOf(1,2,3)){v->if(v==2)error("callback");sequenceOf(v)}
                    }catch(e:IllegalStateException){println("throw:"+e.message)}
                    catch(e:NoSuchMethodError){println("throw:missing")}
                }
                """
            let negative = """
                package flatconsumer
                fun invalid(values:Iterable<Int>):List<Int> = values.flatMap { it.toString() }
                fun nullable(values:Iterable<Int>, callback:(Int)->Sequence<Int>?):List<Int> = values.flatMap(callback)
                """
            let expected = "sequence:[null, null, b, b]:[outer, hasOuter, nextOuter:null, transform:null, inner:null, hasInner:null, nextInner:null, hasInner:null, nextInner:null, hasInner:null, hasOuter, nextOuter:a, transform:a, inner:a, hasInner:a, hasOuter, nextOuter:b, transform:b, inner:b, hasInner:b, nextInner:b, hasInner:b, nextInner:b, hasInner:b, hasOuter]\nempty:[]\nliteral:[2, -2, 3, -3]\niterable:[2, -2, 3, -3]\niterableLiteral:[2, -2, 3, -3]\nthrow:callback\n"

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
            let provider = try jvmTool("javap", ["-p", "-s", "-classpath", ownStdlib.path, "kotlin.collections.CollectionsKt"], root: root)
            try #require(provider.exitCode == 0, "\(provider.stderr)")
            #expect(provider.stdout.contains("flatMapSequence(java.lang.Iterable"))
            #expect(provider.stdout.contains("flatMap(java.lang.Iterable"))
            #expect(provider.stdout.contains("(Ljava/lang/Iterable;Lkotlin/jvm/functions/Function1;)Ljava/util/List;"))
            for (index, classpath) in [runtime, [ownStdlib.path]].enumerated() {
                let extensionName = mode == .jvmJar ? ".jar" : ""
                let (generated, exit, diagnostics) = try m22Build(root: root,
                    sources: [("Consumer.kt", consumer)], name: "flatmap-sequence-\(index)" + extensionName, mode: mode, classpath: classpath)
                try #require(exit == 0, "\(diagnostics.map(\.message))")
                let cp = [generated.path, app.path, ownStdlib.path].joined(separator: ":")
                let result = try java(["-Xverify:all", "-cp", cp, "OracleKt"])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout == expected)
                #expect(result.stderr.isEmpty)
                let (_, invalidExit, invalidDiagnostics) = try m22Build(root: root,
                    sources: [("Negative.kt", negative)], name: "flatmap-invalid-\(index)" + extensionName, mode: mode, classpath: classpath)
                #expect(invalidExit != 0)
                #expect(invalidDiagnostics.filter { $0.message.contains("Argument type mismatch") }.count >= 2)
            }
        }
    }
}
#endif
