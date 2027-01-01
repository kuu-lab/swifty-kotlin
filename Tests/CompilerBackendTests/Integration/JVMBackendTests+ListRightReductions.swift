#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func listRightReductionsPreserveSeedAndReverseCallbacks(mode: EmitMode) throws {
        let ownStdlib = try ownStdlibLibrary()
        let runtime = try m11Runtime().components(separatedBy: ":")
        try withWorkspace { root in
            let consumer = """
                package reduceconsumer
                fun <S,T:S> right(values:List<T>,operation:(T,S)->S):S=values.reduceRight(operation)
                fun <S,T:S> indexed(values:List<T>,operation:(Int,T,S)->S):S=values.reduceRightIndexed(operation)
                fun <S,T:S> nullable(values:List<T>,operation:(T,S)->S):S?=values.reduceRightOrNull(operation)
                fun <S,T:S> nullableIndexed(values:List<T>,operation:(Int,T,S)->S):S?=values.reduceRightIndexedOrNull(operation)
                """
            let oracle = """
                import reduceconsumer.*
                class Tracked(private val values:List<String?>):java.util.AbstractList<String?>(){
                    val trace=mutableListOf<String>()
                    override val size:Int get() {trace.add("size");return values.size}
                    override fun isEmpty():Boolean {trace.add("empty");return values.isEmpty()}
                    override fun get(index:Int):String? {error("direct-index")}
                    override fun listIterator(index:Int):MutableListIterator<String?> {
                        trace.add("iterator:$index")
                        val cursor=values.toMutableList().listIterator(index)
                        return object:MutableListIterator<String?> by cursor {
                            override fun hasPrevious():Boolean {trace.add("hasPrevious");return cursor.hasPrevious()}
                            override fun previousIndex():Int {val i=cursor.previousIndex();trace.add("previousIndex:$i");return i}
                            override fun previous():String? {val value=cursor.previous();trace.add("previous:$value");return value}
                        }
                    }
                }
                fun main(){
                    for(values in listOf(emptyList<String?>(),listOf(null),listOf("a",null,"c"))){
                        for(name in listOf("right","indexed","nullable","nullableIndexed")){
                            val x=Tracked(values)
                            try{
                                val r:Any?=when(name){
                                    "right"->right<Any?,String?>(x){v,a->x.trace.add("op:$v:$a");"($v+$a)"}
                                    "indexed"->indexed<Any?,String?>(x){i,v,a->x.trace.add("op:$i:$v:$a");"$i:$v:$a"}
                                    "nullable"->nullable<Any?,String?>(x){v,a->x.trace.add("op:$v:$a");"($v+$a)"}
                                    else->nullableIndexed<Any?,String?>(x){i,v,a->x.trace.add("op:$i:$v:$a");"$i:$v:$a"}
                                }
                                println("$name:$r:${x.trace}")
                            }catch(e:UnsupportedOperationException){println("$name:${e.message}:${x.trace}")}
                            catch(e:NoSuchMethodError){println("$name:missing")}
                        }
                    }
                    val x=Tracked(listOf("a","b","c"))
                    try{
                        nullableIndexed<Any?,String?>(x){i,v,a->x.trace.add("op:$i:$v:$a");if(v=="b")error("callback");"$v:$a"}
                    }catch(e:IllegalStateException){println("throw:${e.message}:${x.trace}")}
                    catch(e:NoSuchMethodError){println("throw:missing")}
                }
                """
            let expected = "right:Empty list can't be reduced.:[size, iterator:0, hasPrevious]\nindexed:Empty list can't be reduced.:[size, iterator:0, hasPrevious]\nnullable:null:[size, iterator:0, hasPrevious]\nnullableIndexed:null:[size, iterator:0, hasPrevious]\nright:null:[size, iterator:1, hasPrevious, previous:null, hasPrevious]\nindexed:null:[size, iterator:1, hasPrevious, previous:null, hasPrevious]\nnullable:null:[size, iterator:1, hasPrevious, previous:null, hasPrevious]\nnullableIndexed:null:[size, iterator:1, hasPrevious, previous:null, hasPrevious]\nright:(a+(null+c)):[size, iterator:3, hasPrevious, previous:c, hasPrevious, previous:null, op:null:c, hasPrevious, previous:a, op:a:(null+c), hasPrevious]\nindexed:0:a:1:null:c:[size, iterator:3, hasPrevious, previous:c, hasPrevious, previousIndex:1, previous:null, op:1:null:c, hasPrevious, previousIndex:0, previous:a, op:0:a:1:null:c, hasPrevious]\nnullable:(a+(null+c)):[size, iterator:3, hasPrevious, previous:c, hasPrevious, previous:null, op:null:c, hasPrevious, previous:a, op:a:(null+c), hasPrevious]\nnullableIndexed:0:a:1:null:c:[size, iterator:3, hasPrevious, previous:c, hasPrevious, previousIndex:1, previous:null, op:1:null:c, hasPrevious, previousIndex:0, previous:a, op:0:a:1:null:c, hasPrevious]\nthrow:callback:[size, iterator:3, hasPrevious, previous:c, hasPrevious, previousIndex:1, previous:b, op:1:b:c]\n"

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
            for name in ["reduceRight", "reduceRightIndexed", "reduceRightOrNull", "reduceRightIndexedOrNull"] {
                #expect(provider.stdout.contains("\(name)(java.util.List"))
            }
            for (index, classpath) in [runtime, [ownStdlib.path]].enumerated() {
                let name = "list-right-reduce-\(index)" + (mode == .jvmJar ? ".jar" : "")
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
