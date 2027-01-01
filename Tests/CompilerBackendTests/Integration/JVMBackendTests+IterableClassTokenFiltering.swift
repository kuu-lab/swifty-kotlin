#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func iterableClassTokenFilteringUsesOrdinaryJvmFacade(mode: EmitMode) throws {
        let ownStdlib = try ownStdlibLibrary()
        let runtime = try m11Runtime().components(separatedBy: ":")
        try withWorkspace { root in
            let consumer = #"""
                package filterclass
                fun <R> filter(items:Iterable<*>,klass:java.lang.Class<R>):List<R> = items.filterIsInstance(klass)
                fun <C:MutableCollection<in R>,R> filterTo(items:Iterable<*>,dest:C,klass:java.lang.Class<R>):C = items.filterIsInstanceTo(dest,klass)
                """#
            let oracle = #"""
                import filterclass.*
                open class Parent(val n:Int){override fun toString()="p$n"}
                class Child(n:Int):Parent(n)
                class Trace(val values:List<Any?>, val events:MutableList<String>):Iterable<Any?>{
                    override fun iterator():Iterator<Any?>{
                        events.add("iterator")
                        val source=values.iterator()
                        return object:Iterator<Any?>{
                            override fun hasNext():Boolean {val r=source.hasNext();events.add("has:$r");return r}
                            override fun next():Any? {val r=source.next();events.add("next:$r");return r}
                        }
                    }
                }
                class Destination(val events:MutableList<String>):ArrayList<Any?>(){
                    override fun add(element:Any?):Boolean{events.add("add:$element");return super.add(element)}
                }
                fun main(){
                    val values=listOf(null,Parent(1),Child(2),"s",4)
                    val events=mutableListOf<String>()
                    try{val x=filter(Trace(values,events),Parent::class.java);println("parent:$x:${x.javaClass.name}:$events")}catch(e:NoSuchMethodError){println("parent:missing")}
                    events.clear()
                    val d=Destination(events);d.add("seed");events.clear()
                    try{val x=filterTo(Trace(values,events),d,Parent::class.java);println("dest:${x===d}:$d:$events")}catch(e:NoSuchMethodError){println("dest:missing")}
                    try{println("primitive:${filter(values,Int::class.java)}");println("boxed:${filter(values,Int::class.javaObjectType)}")}catch(e:NoSuchMethodError){println("primitive:missing")}
                    try{println("empty:${filter(emptyList<Any?>(),Parent::class.java)}")}catch(e:NoSuchMethodError){println("empty:missing")}
                }
                """#
            let expected = "parent:[p1, p2]:java.util.ArrayList:[iterator, has:true, next:null, has:true, next:p1, has:true, next:p2, has:true, next:s, has:true, next:4, has:false]\ndest:true:[seed, p1, p2]:[iterator, has:true, next:null, has:true, next:p1, add:p1, has:true, next:p2, add:p2, has:true, next:s, has:true, next:4, has:false]\nprimitive:[]\nboxed:[4]\nempty:[]\n"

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
                let name = "iterable-class-token-filter-\(index)" + (mode == .jvmJar ? ".jar" : "")
                let (generated, exit, diagnostics) = try m22Build(root: root,
                    sources: [("Consumer.kt", consumer)], name: name, mode: mode, classpath: classpath)
                try #require(exit == 0, "\(diagnostics.map(\.message))")
                let cp = [generated.path, app.path, ownStdlib.path].joined(separator: ":")
                let result = try java(["-Xverify:all", "-cp", cp, "OracleKt"])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout == expected)
                #expect(result.stderr.isEmpty)
                let listing = try jvmTool("javap", ["-c", "-p", "-s", "-classpath", cp, "filterclass.ConsumerKt"], root: root)
                try #require(listing.exitCode == 0, "\(listing.stderr)")
                #expect(listing.stdout.contains("Method kotlin/collections/CollectionsKt.filterIsInstance:(Ljava/lang/Iterable;Ljava/lang/Class;)Ljava/util/List;"))
                #expect(listing.stdout.contains("Method kotlin/collections/CollectionsKt.filterIsInstanceTo:(Ljava/lang/Iterable;Ljava/util/Collection;Ljava/lang/Class;)Ljava/util/Collection;"))
            }
        }
    }
}
#endif
