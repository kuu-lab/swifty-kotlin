#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func sortedSetFactoriesUseOrdinaryJvmTreeSet(mode: EmitMode) throws {
        let ownStdlib = try ownStdlibLibrary()
        let runtime = try m11Runtime().components(separatedBy: ":")
        try withWorkspace { root in
            let consumer = """
                package sortset
                fun <T> natural(vararg values:T):java.util.TreeSet<T> = sortedSetOf(*values)
                fun <T> explicit(comparator:Comparator<in T>,vararg values:T):java.util.TreeSet<T> = sortedSetOf(comparator,*values)
                """
            let oracle = """
                import sortset.*
                fun main(){
                    try{
                        val x=natural(3,1,2,1)
                        println("natural:$x:${x.javaClass.name}:${x.comparator()}")
                        println("mutate:${x.add(4)}:$x")
                        println("empty:${natural<Int>()}")
                    }catch(e:NoSuchMethodError){println("natural:missing")}
                    val trace=mutableListOf<String>()
                    val comp=Comparator<Any?>{a,b->trace.add("$a:$b");val left=a?.toString() ?: "";val right=b?.toString() ?: "";right.compareTo(left)}
                    try{
                        val x=explicit<String?>(comp,"b",null,"a","b")
                        println("explicit:$x:${x.comparator()===comp}:$trace")
                    }catch(e:NoSuchMethodError){println("explicit:missing")}
                    try{ natural<Any>(Any()); println("unexpected") }
                    catch(e:ClassCastException){println("classcast")}
                    catch(e:NoSuchMethodError){println("classcast:missing")}
                    try{ natural<String?>(null);println("unexpected") }
                    catch(e:NullPointerException){println("null-rejected")}
                    catch(e:NoSuchMethodError){println("null:missing")}
                }
                """
            let expected = "natural:[1, 2, 3]:java.util.TreeSet:null\nmutate:true:[1, 2, 3, 4]\nempty:[]\nexplicit:[b, a, null]:true:[b:b, null:b, a:b, a:null, b:a, b:b]\nclasscast\nnull-rejected\n"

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
                let name = "sorted-set-factory-\(index)" + (mode == .jvmJar ? ".jar" : "")
                let (generated, exit, diagnostics) = try m22Build(root: root,
                    sources: [("Consumer.kt", consumer)], name: name, mode: mode, classpath: classpath)
                try #require(exit == 0, "\(diagnostics.map(\.message))")
                let cp = [generated.path, app.path, ownStdlib.path].joined(separator: ":")
                let result = try java(["-Xverify:all", "-cp", cp, "OracleKt"])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout == expected)
                #expect(result.stderr.isEmpty)
                let listing = try jvmTool("javap", ["-c", "-p", "-s", "-classpath", cp, "sortset.ConsumerKt"], root: root)
                try #require(listing.exitCode == 0, "\(listing.stderr)")
                #expect(listing.stdout.contains("Method kotlin/collections/SetsKt.sortedSetOf:([Ljava/lang/Object;)Ljava/util/TreeSet;"))
                #expect(listing.stdout.contains("Method kotlin/collections/SetsKt.sortedSetOf:(Ljava/util/Comparator;[Ljava/lang/Object;)Ljava/util/TreeSet;"))
            }
        }
    }
}
#endif
