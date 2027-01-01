#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func iterableShuffledCopiesBeforeOrdinaryJvmShuffle(mode: EmitMode) throws {
        let ownStdlib = try ownStdlibLibrary()
        let runtime = try m11Runtime().components(separatedBy: ":")
        try withWorkspace { root in
            let consumer = """
                package shuffleconsumer
                fun <T> shuffledCopy(values:Iterable<T>):List<T> = values.shuffled()
                fun <T> seededCopy(values:Iterable<T>, random:kotlin.random.Random):List<T> = values.shuffled(random)
                """
            let oracle = """
                import shuffleconsumer.*
                class Tracked(val values:List<String?>):Iterable<String?>{
                    val trace=mutableListOf<String>()
                    override fun iterator():Iterator<String?> {
                        trace.add("iterator")
                        val cursor=values.iterator()
                        return object:Iterator<String?>{
                            override fun hasNext():Boolean {trace.add("hasNext");return cursor.hasNext()}
                            override fun next():String? { val v=cursor.next();trace.add("next:$v");return v }
                        }
                    }
                }
                class ZeroRandom:kotlin.random.Random(){
                    val trace=mutableListOf<Int>()
                    override fun nextBits(bitCount:Int):Int { trace.add(bitCount);return 0 }
                }
                fun main(){
                    val source=mutableListOf(null,"a","b","a")
                    val tracked=Tracked(source)
                    try {
                        val result=shuffledCopy(tracked)
                        println("custom:"+result.size+":"+result.count{it==null}+":"+result.count{it=="a"}+":"+result.count{it=="b"}+":"+tracked.trace)
                        println("original:"+source)
                        println("separate:"+(shuffledCopy(source)!==source))
                        println("empty:"+shuffledCopy(emptyList<Int>()))
                        println("singleton:"+shuffledCopy(listOf("single")))
                    } catch(e:NoSuchMethodError) { println("missing-noarg") }
                    val random=ZeroRandom()
                    val seeded=seededCopy(listOf("a","b","c","d"),random)
                    println("seeded:$seeded:"+random.trace)
                }
                """
            let expected = "custom:4:1:2:1:[iterator, hasNext, next:null, hasNext, next:a, hasNext, next:b, hasNext, next:a, hasNext]\noriginal:[null, a, b, a]\nseparate:true\nempty:[]\nsingleton:[single]\nseeded:[b, c, d, a]:[2, 32, 1]\n"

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
                let name = "iterable-shuffled-\(index)" + (mode == .jvmJar ? ".jar" : "")
                let (generated, exit, diagnostics) = try m22Build(root: root,
                    sources: [("Consumer.kt", consumer)], name: name, mode: mode, classpath: classpath)
                try #require(exit == 0, "\(diagnostics.map(\.message))")
                let cp = [generated.path, app.path, ownStdlib.path].joined(separator: ":")
                let result = try java(["-Xverify:all", "-cp", cp, "OracleKt"])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout == expected)
                #expect(result.stderr.isEmpty)
                let listing = try jvmTool("javap", ["-c", "-p", "-s", "-classpath", cp, "shuffleconsumer.ConsumerKt"], root: root)
                try #require(listing.exitCode == 0, "\(listing.stderr)")
                #expect(listing.stdout.contains("Method kotlin/collections/CollectionsKt.shuffled:(Ljava/lang/Iterable;)Ljava/util/List;"))
                #expect(listing.stdout.contains("Method kotlin/collections/CollectionsKt.shuffled:(Ljava/lang/Iterable;Lkotlin/random/Random;)Ljava/util/List;"))
            }
        }
    }
}
#endif
