#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func toMapDestinationPreservesVarianceIdentityAndDispatch(mode: EmitMode) throws {
        let ownStdlib = try ownStdlibLibrary()
        let runtime = try m11Runtime().components(separatedBy: ":")
        try withWorkspace { root in
            let consumer = """
                package mapdest
                fun <K,V,M:MutableMap<in K,in V>> iterable(values:Iterable<Pair<K,V>>, dest:M):M=values.toMap(dest)
                fun <K,V,M:MutableMap<in K,in V>> array(values:Array<out Pair<K,V>>, dest:M):M=values.toMap(dest)
                fun <K,V,M:MutableMap<in K,in V>> sequence(values:Sequence<Pair<K,V>>, dest:M):M=values.toMap(dest)
                fun <K,V,M:MutableMap<in K,in V>> mapping(values:Map<out K,V>, dest:M):M=values.toMap(dest)
                """
            let oracle = """
                import mapdest.*
                class Dest:java.util.LinkedHashMap<Any?,Any?>(){
                    val trace=mutableListOf<String>()
                    override fun put(key:Any?,value:Any?):Any? {
                        trace.add("put:$key:$value")
                        if(key=="fail")error("put-failed")
                        return super.put(key,value)
                    }
                    override fun putAll(from:Map<out Any?,Any?>) {
                        trace.add("putAll:"+from.size)
                        super.putAll(from)
                    }
                }
                fun main(){
                    val pairs=listOf("a" to 1,"b" to null,"a" to 3,null to 4)
                    for(route in listOf("iter","array","sequence","map","empty","failure")){
                        val dest=Dest()
                        dest["prior"]=9;dest.trace.clear()
                        try{
                            val result=when(route){
                                "iter"->iterable(pairs,dest)
                                "array"->array(pairs.toTypedArray(),dest)
                                "sequence"->sequence(pairs.asSequence(),dest)
                                "map"->mapping(linkedMapOf("a" to 3,"b" to null,null to 4),dest)
                                "empty"->iterable(emptyList<Pair<String?,Int?>>(),dest)
                                else->iterable(listOf("ok" to 1,"fail" to 2,"after" to 3),dest)
                            }
                            println("$route:${result===dest}:$dest:${dest.trace}")
                        }catch(e:NoSuchMethodError){println("$route:missing")}
                        catch(e:IllegalStateException){println("$route:${e.message}:$dest:${dest.trace}")}
                    }
                }
                """
            let expected = "iter:true:{prior=9, a=3, b=null, null=4}:[put:a:1, put:b:null, put:a:3, put:null:4]\narray:true:{prior=9, a=3, b=null, null=4}:[put:a:1, put:b:null, put:a:3, put:null:4]\nsequence:true:{prior=9, a=3, b=null, null=4}:[put:a:1, put:b:null, put:a:3, put:null:4]\nmap:true:{prior=9, a=3, b=null, null=4}:[putAll:3]\nempty:true:{prior=9}:[]\nfailure:put-failed:{prior=9, ok=1}:[put:ok:1, put:fail:2]\n"

            try consumer.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            try oracle.write(to: root.appendingPathComponent("Oracle.kt"), atomically: true, encoding: .utf8)
            let reference = root.appendingPathComponent("reference.jar")
            let referenceBuild = try jvmTool("kotlinc", ["Consumer.kt", "-cp", runtime.joined(separator: ":"), "-d", reference.path], root: root)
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
            for (index, classpath) in [runtime, [ownStdlib.path]].enumerated() {
                let name = "map-destination-\(index)" + (mode == .jvmJar ? ".jar" : "")
                let (generated, exit, diagnostics) = try m22Build(root: root,
                    sources: [("Consumer.kt", consumer)], name: name, mode: mode, classpath: classpath)
                try #require(exit == 0, "\(diagnostics.map(\.message))")
                let cp = [generated.path, app.path, ownStdlib.path].joined(separator: ":")
                let result = try java(["-Xverify:all", "-cp", cp, "OracleKt"])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout == expected)
                #expect(result.stderr.isEmpty)
                let listing = try jvmTool("javap", ["-c", "-p", "-s", "-classpath", cp, "mapdest.ConsumerKt"], root: root)
                try #require(listing.exitCode == 0, "\(listing.stderr)")
                for receiver in ["Ljava/lang/Iterable;", "[Lkotlin/Pair;", "Lkotlin/sequences/Sequence;", "Ljava/util/Map;"] {
                    #expect(listing.stdout.contains("Method kotlin/collections/MapsKt.toMap:(\(receiver)Ljava/util/Map;)Ljava/util/Map;"))
                }
            }
        }
    }
}
#endif
