#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func comparatorBinarySearchUsesOrdinaryJvmFacade(mode: EmitMode) throws {
        let ownStdlib = try ownStdlibLibrary()
        let runtime = try m11Runtime().components(separatedBy: ":")
        try withWorkspace { root in
            let consumer = """
                package searchconsumer
                fun <T> explicit(values:List<T>,item:T,comparator:Comparator<in T>,from:Int,to:Int):Int=values.binarySearch(item,comparator,from,to)
                fun <T> defaults(values:List<T>,item:T,comparator:Comparator<in T>):Int=values.binarySearch(item, comparator)
                fun <T> named(values:List<T>,item:T,comparator:Comparator<in T>,from:Int):Int=values.binarySearch(element=item,comparator=comparator,fromIndex=from)
                """
            let oracle = """
                import searchconsumer.*
                private class Tracked(private val trace:MutableList<String>):AbstractList<String?>() {
                    val values=listOf(null,"a","bb","ddd","eeee")
                    override val size:Int get(){trace.add("size");return values.size}
                    override fun get(index:Int):String? {trace.add("get:$index");return values[index]}
                }
                private fun <T> seek(values:List<T>, item:T, comparator:Comparator<in T>, from:Int,to:Int):Int = explicit(values,item,comparator,from,to)
                private fun check(item:String?,from:Int,to:Int,throwing:Boolean=false) {
                    val trace=mutableListOf<String>()
                    val values=Tracked(trace)
                    val comparator=Comparator<String?> { a,b -> trace.add("cmp:$a:$b"); if(throwing) throw IllegalStateException("comparator"); (a?.length?:-1).compareTo(b?.length?:-1) }
                    try { println("result:${seek(values,item,comparator,from,to)}:${trace.joinToString(",")}") }
                    catch(e:IllegalArgumentException){println("argument:${e.message}:${trace.joinToString(",")}")}
                    catch(e:IndexOutOfBoundsException){println("bounds:${e.message}:${trace.joinToString(",")}")}
                    catch(e:IllegalStateException){println("throw:${e.message}:${trace.joinToString(",")}")}
                }
                private fun defaultsTrace(namedCall:Boolean) {
                    val trace=mutableListOf<String>()
                    val values=Tracked(trace)
                    val comparator=Comparator<String?> { a,b -> trace.add("cmp:$a:$b"); (a?.length?:-1).compareTo(b?.length?:-1) }
                    val result=if(namedCall) named(values,"xx",comparator,1) else defaults(values,"xx",comparator)
                    println("default:$namedCall:$result:${trace.joinToString(",")}")
                }
                fun main() {
                    defaultsTrace(false)
                    defaultsTrace(true)
                    check("xx",0,5)
                    check(null,0,5)
                    check("xxxxx",0,5)
                    check("a",2,4)
                    check("bb",3,3)
                    check("bb",3,2)
                    check("bb",-1,2)
                    check("bb",0,6)
                    check("bb",0,5,true)
                }
                """
            let expected = "default:false:2:size,size,get:2,cmp:bb:xx\ndefault:true:2:size,size,get:2,cmp:bb:xx\nresult:2:size,get:2,cmp:bb:xx\nresult:0:size,get:2,cmp:bb:null,get:0,cmp:null:null\nresult:-6:size,get:2,cmp:bb:xxxxx,get:3,cmp:ddd:xxxxx,get:4,cmp:eeee:xxxxx\nresult:-3:size,get:2,cmp:bb:a\nresult:-4:size\nargument:fromIndex (3) is greater than toIndex (2).:size\nbounds:fromIndex (-1) is less than zero.:size\nbounds:toIndex (6) is greater than size (5).:size\nthrow:comparator:size,get:2,cmp:bb:bb\n"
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
                let name = "comparator-search-\(index)" + (mode == .jvmJar ? ".jar" : "")
                let (generated, exit, diagnostics) = try m22Build(root: root,
                    sources: [("Consumer.kt", consumer)], name: name, mode: mode, classpath: classpath)
                try #require(exit == 0, "\(diagnostics.map(\.message))")
                let cp = [generated.path, app.path, ownStdlib.path].joined(separator: ":")
                let result = try java(["-Xverify:all", "-cp", cp, "OracleKt"])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout == expected)
                #expect(result.stderr.isEmpty)
                let listing = try jvmTool("javap", ["-c", "-p", "-s", "-classpath", cp, "searchconsumer.ConsumerKt"], root: root)
                try #require(listing.exitCode == 0, "\(listing.stderr)")
                #expect(listing.stdout.contains("Method kotlin/collections/CollectionsKt.binarySearch:(Ljava/util/List;Ljava/lang/Object;Ljava/util/Comparator;II)I"))
            }
        }
    }
}
#endif
