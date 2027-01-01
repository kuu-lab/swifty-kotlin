#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func listRightFoldsUseReverseIteratorAndOrderedCallbacks(mode: EmitMode) throws {
        let ownStdlib = try ownStdlibLibrary()
        let runtime = try m11Runtime().components(separatedBy: ":")
        try withWorkspace { root in
            let consumer = """
                package foldconsumer
                fun <T,R> right(values:List<T>, initial:R, operation:(T,R)->R):R = values.foldRight(initial,operation)
                fun <T,R> indexed(values:List<T>, initial:R, operation:(Int,T,R)->R):R = values.foldRightIndexed(initial,operation)
                """
            let oracle = """
                import foldconsumer.*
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
                        val x=Tracked(values)
                        try{
                            val result=right<String?,String?>(x,null){v,a->x.trace.add("op:$v:$a");"($v+$a)"}
                            println("right:$result:"+x.trace)
                        }catch(e:NoSuchMethodError){println("right:missing")}
                        val y=Tracked(values)
                        try{
                            val result=indexed<String?,Any?>(y,7){i,v,a->y.trace.add("op:$i:$v:$a");"$i:$v:$a"}
                            println("indexed:$result:"+y.trace)
                        }catch(e:NoSuchMethodError){println("indexed:missing")}
                    }
                    val x=Tracked(listOf("a","b","c"))
                    try{
                        right(x,"start"){v,a->x.trace.add("op:$v:$a");if(v=="b")error("callback");"$v:$a"}
                    }catch(e:IllegalStateException){println("throw:"+e.message+":"+x.trace)}
                    catch(e:NoSuchMethodError){println("throw:missing")}
                }
                """
            let expected = "right:null:[empty]\nindexed:7:[empty]\nright:(null+null):[empty, size, iterator:1, hasPrevious, previous:null, op:null:null, hasPrevious]\nindexed:0:null:7:[empty, size, iterator:1, hasPrevious, previousIndex:0, previous:null, op:0:null:7, hasPrevious]\nright:(a+(null+(c+null))):[empty, size, iterator:3, hasPrevious, previous:c, op:c:null, hasPrevious, previous:null, op:null:(c+null), hasPrevious, previous:a, op:a:(null+(c+null)), hasPrevious]\nindexed:0:a:1:null:2:c:7:[empty, size, iterator:3, hasPrevious, previousIndex:2, previous:c, op:2:c:7, hasPrevious, previousIndex:1, previous:null, op:1:null:2:c:7, hasPrevious, previousIndex:0, previous:a, op:0:a:1:null:2:c:7, hasPrevious]\nthrow:callback:[empty, size, iterator:3, hasPrevious, previous:c, op:c:start, hasPrevious, previous:b, op:b:c:start]\n"

            try consumer.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            try oracle.write(to: root.appendingPathComponent("Oracle.kt"), atomically: true, encoding: .utf8)
            let reference = root.appendingPathComponent("reference.jar")
            // Keep physical ABI calls instead of kotlinc inlining away the provider test.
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
            #expect(provider.stdout.contains("foldRight(java.util.List"))
            #expect(provider.stdout.contains("foldRightIndexed(java.util.List"))
            #expect(provider.stdout.contains("(Ljava/util/List;Ljava/lang/Object;Lkotlin/jvm/functions/Function2;)Ljava/lang/Object;"))
            #expect(provider.stdout.contains("(Ljava/util/List;Ljava/lang/Object;Lkotlin/jvm/functions/Function3;)Ljava/lang/Object;"))
            for (index, classpath) in [runtime, [ownStdlib.path]].enumerated() {
                let name = "list-right-fold-\(index)" + (mode == .jvmJar ? ".jar" : "")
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
