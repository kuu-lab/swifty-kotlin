#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func sequenceAssociationDestinationsUseOrdinaryJvmFacade(mode: EmitMode) throws {
        let ownStdlib = try ownStdlibLibrary()
        let runtime = try m11Runtime().components(separatedBy: ":")
        try withWorkspace { root in
            let consumer = #"""
                package seqdest
                fun <T,K,V,M:MutableMap<in K,in V>> pairTo(s:Sequence<T>,d:M,f:(T)->Pair<K,V>):M=s.associateTo(d,f)
                fun <T,K,M:MutableMap<in K,in T>> keyTo(s:Sequence<T>,d:M,f:(T)->K):M=s.associateByTo(d,f)
                fun <T,K,V,M:MutableMap<in K,in V>> bothTo(s:Sequence<T>,d:M,k:(T)->K,v:(T)->V):M=s.associateByTo(d,k,v)
                """#
            let oracle = #"""
                import seqdest.*
                class TraceMap: LinkedHashMap<Any?,Any?>(){
                    val events=mutableListOf<String>()
                    override fun put(key:Any?,value:Any?):Any? {events.add("put:$key:$value");return super.put(key,value)}
                }
                fun main(){
                    val d=TraceMap()
                    try{
                        val x=pairTo(sequenceOf("a","b","a"),d){d.events.add("transform:$it");Pair(it,it.length)}
                        println("pair:${x===d}:$d:${d.events}")
                    }catch(e:NoSuchMethodError){println("pair:missing")}
                    val e=TraceMap()
                    try{
                        val x=keyTo(sequenceOf("a",null,"b"),e){e.events.add("key:$it");it?.length}
                        println("key:${x===e}:$e:${e.events}")
                    }catch(e:NoSuchMethodError){println("key:missing")}
                    val f=TraceMap()
                    try{
                        val x=bothTo(sequenceOf(1,2,3),f,{f.events.add("key:$it");it%2},{f.events.add("value:$it");if(it==2)null else it.toString()})
                        println("both:${x===f}:$f:${f.events}")
                    }catch(e:NoSuchMethodError){println("both:missing")}
                    val g=TraceMap()
                    try{
                        try{bothTo(sequenceOf(1,2),g,{g.events.add("key:$it");it},{g.events.add("value:$it");if(it==2)throw IllegalStateException("stop") else it})}
                        catch(e:IllegalStateException){println("partial:$g:${g.events}:${e.message}")}
                    }catch(e:NoSuchMethodError){println("partial:missing")}
                    try{
                        val x=pairTo(emptySequence<Int>(),g){error("unexpected")}
                        println("empty:${x===g}:$g")
                    }catch(e:NoSuchMethodError){println("empty:missing")}
                }
                """#
            let expected = "pair:true:{a=1, b=1}:[transform:a, put:a:1, transform:b, put:b:1, transform:a, put:a:1]\nkey:true:{1=b, null=null}:[key:a, put:1:a, key:null, put:null:null, key:b, put:1:b]\nboth:true:{1=3, 0=null}:[key:1, value:1, put:1:1, key:2, value:2, put:0:null, key:3, value:3, put:1:3]\npartial:{1=1}:[key:1, value:1, put:1:1, key:2, value:2]:stop\nempty:true:{1=1}\n"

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
            let physical = try jvmTool("javap", ["-p", "-s", "-classpath", ownStdlib.path, "kotlin.sequences.SequencesKt"], root: root)
            try #require(physical.exitCode == 0, "\(physical.stderr)")
            #expect(physical.stdout.contains(" M associateTo(kotlin.sequences.Sequence<? extends T>, M, kotlin.jvm.functions.Function1<? super T, ? extends kotlin.Pair<? extends K, ? extends V>>);"))
            #expect(physical.stdout.contains(" M associateByTo(kotlin.sequences.Sequence<? extends T>, M, kotlin.jvm.functions.Function1<? super T, ? extends K>);"))
            #expect(physical.stdout.contains(" M associateByTo(kotlin.sequences.Sequence<? extends T>, M, kotlin.jvm.functions.Function1<? super T, ? extends K>, kotlin.jvm.functions.Function1<? super T, ? extends V>);"))
            for (index, classpath) in [runtime, [ownStdlib.path]].enumerated() {
                let name = "seq-associate-destination-\(index)" + (mode == .jvmJar ? ".jar" : "")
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
