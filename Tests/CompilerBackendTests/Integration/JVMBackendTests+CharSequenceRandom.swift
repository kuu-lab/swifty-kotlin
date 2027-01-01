#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func charSequenceRandomUsesLengthDrawAndUtf16Index(mode: EmitMode) throws {
        let ownStdlib = try ownStdlibLibrary()
        let runtime = try m11Runtime().components(separatedBy: ":")
        try withWorkspace { root in
            let consumer = #"""
                package charrandom
                fun choose(values:CharSequence,random:kotlin.random.Random):Char=values.random(random)
                fun nullable(values:CharSequence,random:kotlin.random.Random):Char?=values.randomOrNull(random)
                """#
            let oracle = #"""
                import charrandom.*
                class Scripted(private val trace:MutableList<String>,private val throwing:Boolean=false):kotlin.random.Random(){
                    override fun nextBits(bitCount:Int):Int = error("unexpected bits")
                    override fun nextInt(until:Int):Int{
                        trace.add("draw:$until")
                        if(throwing)error("random")
                        return until-1
                    }
                }
                fun main(){
                    for(value in listOf("","x","a\uD83D\uDE00")){
                        for(name in listOf("choose","nullable")){
                            val x=Tracked(value)
                            val random=Scripted(x.trace)
                            try{
                                val result=if(name=="choose")choose(x,random) else nullable(x,random)
                                println("$name:${result?.code}:${x.trace}")
                            }catch(e:NoSuchElementException){println("$name:${e.message}:${x.trace}")}
                            catch(e:NoSuchMethodError){println("$name:missing")}
                        }
                    }
                    val x=Tracked("ab")
                    try{choose(x,Scripted(x.trace,true))}
                    catch(e:IllegalStateException){println("throw:${e.message}:${x.trace}")}
                    catch(e:NoSuchMethodError){println("throw:missing")}
                }
                """#
            let tracked = #"""
                import java.util.*;
                public class Tracked implements CharSequence {
                    final String values;
                    public final List<String> trace=new ArrayList<>();
                    public Tracked(String values){this.values=values;}
                    public int length(){trace.add("length");return values.length();}
                    public boolean isEmpty(){trace.add("isEmpty");return values.isEmpty();}
                    public char charAt(int index){trace.add("get:"+index);return values.charAt(index);}
                    public CharSequence subSequence(int from,int to){throw new AssertionError("subSequence");}
                    public String toString(){throw new AssertionError("toString");}
                }
                """#
            let expected = "choose:Char sequence is empty.:[length]\nnullable:null:[length]\nchoose:120:[length, length, draw:1, get:0]\nnullable:120:[length, length, draw:1, get:0]\nchoose:56832:[length, length, draw:3, get:2]\nnullable:56832:[length, length, draw:3, get:2]\nthrow:random:[length, length, draw:2]\n"

            try consumer.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            try oracle.write(to: root.appendingPathComponent("Oracle.kt"), atomically: true, encoding: .utf8)
            try tracked.write(to: root.appendingPathComponent("Tracked.java"), atomically: true, encoding: .utf8)
            let javaClasses = root.appendingPathComponent("java-classes", isDirectory: true)
            try FileManager.default.createDirectory(at: javaClasses, withIntermediateDirectories: true)
            let javaBuild = try jvmTool("javac", ["-d", javaClasses.path, "Tracked.java"], root: root)
            try #require(javaBuild.exitCode == 0, "\(javaBuild.stderr)")
            let reference = root.appendingPathComponent("reference.jar")
            let referenceBuild = try jvmTool("kotlinc", ["Consumer.kt", "-cp", runtime.joined(separator: ":"), "-d", reference.path], root: root)
            try #require(referenceBuild.exitCode == 0, "\(referenceBuild.stderr)")
            let app = root.appendingPathComponent("oracle.jar")
            let oracleBuild = try jvmTool("kotlinc", ["Oracle.kt", "-cp", [reference.path, javaClasses.path].joined(separator: ":"), "-d", app.path], root: root)
            try #require(oracleBuild.exitCode == 0, "\(oracleBuild.stderr)")
            for classpath in [runtime, [ownStdlib.path]] {
                let result = try java(["-Xverify:all", "-cp", ([reference.path, app.path, javaClasses.path] + classpath).joined(separator: ":"), "OracleKt"])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout == expected)
                #expect(result.stderr.isEmpty)
            }
            for (index, classpath) in [runtime, [ownStdlib.path]].enumerated() {
                let name = "charsequence-random-\(index)" + (mode == .jvmJar ? ".jar" : "")
                let (generated, exit, diagnostics) = try m22Build(root: root,
                    sources: [("Consumer.kt", consumer)], name: name, mode: mode, classpath: classpath)
                try #require(exit == 0, "\(diagnostics.map(\.message))")
                let cp = [generated.path, app.path, javaClasses.path, ownStdlib.path].joined(separator: ":")
                let result = try java(["-Xverify:all", "-cp", cp, "OracleKt"])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout == expected)
                #expect(result.stderr.isEmpty)
                let listing = try jvmTool("javap", ["-c", "-p", "-s", "-classpath", cp, "charrandom.ConsumerKt"], root: root)
                try #require(listing.exitCode == 0, "\(listing.stderr)")
                #expect(listing.stdout.contains("Method kotlin/text/StringsKt.random:(Ljava/lang/CharSequence;Lkotlin/random/Random;)C"))
                #expect(listing.stdout.contains("Method kotlin/text/StringsKt.randomOrNull:(Ljava/lang/CharSequence;Lkotlin/random/Random;)Ljava/lang/Character;"))
            }
        }
    }
}
#endif
