#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func sequencePredicateTerminalsDistinguishNullAndSecondMatch(mode: EmitMode) throws {
        let ownStdlib = try ownStdlibLibrary()
        let runtime = try m11Runtime().components(separatedBy: ":")
        try withWorkspace { root in
            let consumer = """
                package seqterminal
                fun <T> lastValue(values:Sequence<T>,predicate:(T)->Boolean):T=values.last(predicate)
                fun <T> singleValue(values:Sequence<T>,predicate:(T)->Boolean):T=values.single(predicate)
                fun <T> singleNullable(values:Sequence<T>,predicate:(T)->Boolean):T?=values.singleOrNull(predicate)
                """
            let oracle = """
                import seqterminal.*
                class Tracked(private val values:List<String?>):Sequence<String?>{
                    val trace=mutableListOf<String>()
                    override fun iterator():Iterator<String?>{
                        trace.add("iterator")
                        val cursor=values.iterator()
                        return object:Iterator<String?>{
                            override fun hasNext():Boolean{trace.add("hasNext");return cursor.hasNext()}
                            override fun next():String?{val value=cursor.next();trace.add("next:$value");return value}
                        }
                    }
                }
                fun main(){
                    for(values in listOf(emptyList<String?>(),listOf("a"),listOf("a",null,"b"),listOf(null,null,"after"))){
                        for(name in listOf("last","single","nullable")){
                            val x=Tracked(values)
                            val pred:(String?)->Boolean={v->x.trace.add("predicate:$v");v==null}
                            try{
                                val result=when(name){"last"->lastValue(x,pred);"single"->singleValue(x,pred);else->singleNullable(x,pred)}
                                println("$name:$result:${x.trace}")
                            }catch(e:NoSuchElementException){println("$name:${e.message}:${x.trace}")}
                            catch(e:IllegalArgumentException){println("$name:${e.message}:${x.trace}")}
                            catch(e:NoSuchMethodError){println("$name:missing")}
                        }
                    }
                    val x=Tracked(listOf("a","b","c"))
                    try{singleNullable(x){v->x.trace.add("predicate:$v");if(v=="b")error("callback");false}}
                    catch(e:IllegalStateException){println("throw:${e.message}:${x.trace}")}
                    catch(e:NoSuchMethodError){println("throw:missing")}
                }
                """
            let expected = "last:Sequence contains no element matching the predicate.:[iterator, hasNext]\nsingle:Sequence contains no element matching the predicate.:[iterator, hasNext]\nnullable:null:[iterator, hasNext]\nlast:Sequence contains no element matching the predicate.:[iterator, hasNext, next:a, predicate:a, hasNext]\nsingle:Sequence contains no element matching the predicate.:[iterator, hasNext, next:a, predicate:a, hasNext]\nnullable:null:[iterator, hasNext, next:a, predicate:a, hasNext]\nlast:null:[iterator, hasNext, next:a, predicate:a, hasNext, next:null, predicate:null, hasNext, next:b, predicate:b, hasNext]\nsingle:null:[iterator, hasNext, next:a, predicate:a, hasNext, next:null, predicate:null, hasNext, next:b, predicate:b, hasNext]\nnullable:null:[iterator, hasNext, next:a, predicate:a, hasNext, next:null, predicate:null, hasNext, next:b, predicate:b, hasNext]\nlast:null:[iterator, hasNext, next:null, predicate:null, hasNext, next:null, predicate:null, hasNext, next:after, predicate:after, hasNext]\nsingle:Sequence contains more than one matching element.:[iterator, hasNext, next:null, predicate:null, hasNext, next:null, predicate:null]\nnullable:null:[iterator, hasNext, next:null, predicate:null, hasNext, next:null, predicate:null]\nthrow:callback:[iterator, hasNext, next:a, predicate:a, hasNext, next:b, predicate:b]\n"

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
            let provider = try jvmTool("javap", ["-p", "-s", "-classpath", ownStdlib.path, "kotlin.sequences.SequencesKt"], root: root)
            try #require(provider.exitCode == 0, "\(provider.stderr)")
            for name in ["last", "single", "singleOrNull"] {
                #expect(provider.stdout.contains("\(name)(kotlin.sequences.Sequence<? extends T>, kotlin.jvm.functions.Function1<? super T, java.lang.Boolean>)"))
            }
            for (index, classpath) in [runtime, [ownStdlib.path]].enumerated() {
                let name = "sequence-predicate-terminal-\(index)" + (mode == .jvmJar ? ".jar" : "")
                let (generated, exit, diagnostics) = try m22Build(root: root,
                    sources: [("Consumer.kt", consumer)], name: name, mode: mode, classpath: classpath)
                try #require(exit == 0, "\(diagnostics.map(\.message))")
                let cp = [generated.path, app.path, ownStdlib.path].joined(separator: ":")
                let result = try java(["-Xverify:all", "-cp", cp, "OracleKt"])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout == expected)
                #expect(result.stderr.isEmpty)
            }
        }
    }
}
#endif
