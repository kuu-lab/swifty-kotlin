#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func mapKeyValueFiltersPreserveProjectedReceiverAndGetterOrder(mode: EmitMode) throws {
        let ownStdlib = try ownStdlibLibrary()
        let runtime = try m11Runtime().components(separatedBy: ":")
        try withWorkspace { root in
            let consumer = """
                package mapfilter
                fun <K,V> byKey(values:Map<out K,V>,predicate:(K)->Boolean):Map<K,V> = values.filterKeys(predicate)
                fun <K,V> byValue(values:Map<out K,V>,predicate:(V)->Boolean):Map<K,V> = values.filterValues(predicate)
                """
            let oracle = """
                import mapfilter.*
                class Tracked(private val pairs:List<Pair<String?,Int?>>):java.util.AbstractMap<String?,Int?>(){
                    val trace=mutableListOf<String>()
                    override val entries:MutableSet<MutableMap.MutableEntry<String?,Int?>>
                        get() {
                            trace.add("entries")
                            val result=linkedSetOf<MutableMap.MutableEntry<String?,Int?>>()
                            for(p in pairs) result.add(object:MutableMap.MutableEntry<String?,Int?>{
                                override val key:String? get(){trace.add("key:${p.first}");return p.first}
                                override val value:Int? get(){trace.add("value:${p.second}");return p.second}
                                override fun setValue(newValue:Int?):Int? = error("immutable")
                            })
                            return result
                        }
                }
                fun main(){
                    for(pairs in listOf(emptyList<Pair<String?,Int?>>(),listOf(null to 1,"a" to null,"b" to 2))){
                        val k=Tracked(pairs)
                        try {
                            val r=byKey(k){key->k.trace.add("predicate:$key");key!="a"}
                            println("key:$r:${r!==k}:${k.trace}")
                        }catch(e:NoSuchMethodError){println("key:missing")}
                        val v=Tracked(pairs)
                        try {
                            val r=byValue(v){value->v.trace.add("predicate:$value");value!=2}
                            println("value:$r:${r!==v}:${v.trace}")
                        }catch(e:NoSuchMethodError){println("value:missing")}
                    }
                    val x=Tracked(listOf("a" to 1,"b" to 2,"c" to 3))
                    try{
                        byValue(x){v->x.trace.add("predicate:$v");if(v==2)error("callback");true}
                    }catch(e:IllegalStateException){println("throw:${e.message}:${x.trace}")}
                    catch(e:NoSuchMethodError){println("throw:missing")}
                }
                """
            let expected = "key:{}:true:[entries]\nvalue:{}:true:[entries]\nkey:{null=1, b=2}:true:[entries, key:null, predicate:null, key:null, value:1, key:a, predicate:a, key:b, predicate:b, key:b, value:2]\nvalue:{null=1, a=null}:true:[entries, value:1, predicate:1, key:null, value:1, value:null, predicate:null, key:a, value:null, value:2, predicate:2]\nthrow:callback:[entries, value:1, predicate:1, key:a, value:1, value:2, predicate:2]\n"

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
            let provider = try jvmTool("javap", ["-p", "-s", "-classpath", ownStdlib.path, "kotlin.collections.MapsKt"], root: root)
            try #require(provider.exitCode == 0, "\(provider.stderr)")
            #expect(provider.stdout.contains("filterKeys(java.util.Map<? extends K, ? extends V>, kotlin.jvm.functions.Function1<? super K, java.lang.Boolean>)"))
            #expect(provider.stdout.contains("filterValues(java.util.Map<? extends K, ? extends V>, kotlin.jvm.functions.Function1<? super V, java.lang.Boolean>)"))
            for (index, classpath) in [runtime, [ownStdlib.path]].enumerated() {
                for (shape, source) in [("projected", consumer), ("invariant", consumer.replacingOccurrences(of: "Map<out K,V>", with: "Map<K,V>"))] {
                    let name = "map-filters-\(index)-\(shape)" + (mode == .jvmJar ? ".jar" : "")
                    let (generated, exit, diagnostics) = try m22Build(root: root,
                        sources: [("Consumer.kt", source)], name: name, mode: mode, classpath: classpath)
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
}
#endif
