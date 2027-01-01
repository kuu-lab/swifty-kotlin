#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func primitiveArrayCollectionIndicesPreserveOrderAndBounds(mode: EmitMode) throws {
        let ownStdlib = try ownStdlibLibrary()
        let runtime = try m11Runtime().components(separatedBy: ":")
        try withWorkspace { root in
            let consumer = """
                package indexslice
                fun intSlice(a:IntArray,indices:Collection<Int>):IntArray=a.sliceArray(indices)
                fun longSlice(a:LongArray,indices:Collection<Int>):LongArray=a.sliceArray(indices)
                fun shortSlice(a:ShortArray,indices:Collection<Int>):ShortArray=a.sliceArray(indices)
                fun byteSlice(a:ByteArray,indices:Collection<Int>):ByteArray=a.sliceArray(indices)
                fun charSlice(a:CharArray,indices:Collection<Int>):CharArray=a.sliceArray(indices)
                fun booleanSlice(a:BooleanArray,indices:Collection<Int>):BooleanArray=a.sliceArray(indices)
                fun doubleSlice(a:DoubleArray,indices:Collection<Int>):DoubleArray=a.sliceArray(indices)
                fun floatSlice(a:FloatArray,indices:Collection<Int>):FloatArray=a.sliceArray(indices)
                """
            let oracle = """
                import indexslice.*
                class Tracked(val values:List<Int>):Collection<Int>{
                    val trace=mutableListOf<String>()
                    override val size:Int get(){trace.add("size");return values.size}
                    override fun isEmpty()=values.isEmpty()
                    override fun contains(element:Int)=values.contains(element)
                    override fun containsAll(elements:Collection<Int>)=values.containsAll(elements)
                    override fun iterator():Iterator<Int>{
                        trace.add("iterator")
                        val cursor=values.iterator()
                        return object:Iterator<Int>{
                            override fun hasNext():Boolean{trace.add("hasNext");return cursor.hasNext()}
                            override fun next():Int{val i=cursor.next();trace.add("next:$i");return i}
                        }
                    }
                }
                fun main(){
                    for (indices in listOf(listOf(2,0,2),emptyList(),listOf(-1),listOf(3))) {
                        val x=Tracked(indices)
                        try { println("Int:${intSlice(intArrayOf(1,2,3),x).contentToString()}:${x.trace}") }
                        catch(e:IndexOutOfBoundsException) { println("Int:bounds:${x.trace}") }
                        catch(e:NoSuchMethodError) { println("Int:missing") }
                    }
                    for (indices in listOf(listOf(2,0,2),emptyList(),listOf(-1),listOf(3))) {
                        val x=Tracked(indices)
                        try { println("Long:${longSlice(longArrayOf(1,2,3),x).contentToString()}:${x.trace}") }
                        catch(e:IndexOutOfBoundsException) { println("Long:bounds:${x.trace}") }
                        catch(e:NoSuchMethodError) { println("Long:missing") }
                    }
                    for (indices in listOf(listOf(2,0,2),emptyList(),listOf(-1),listOf(3))) {
                        val x=Tracked(indices)
                        try { println("Short:${shortSlice(shortArrayOf(1,2,3),x).contentToString()}:${x.trace}") }
                        catch(e:IndexOutOfBoundsException) { println("Short:bounds:${x.trace}") }
                        catch(e:NoSuchMethodError) { println("Short:missing") }
                    }
                    for (indices in listOf(listOf(2,0,2),emptyList(),listOf(-1),listOf(3))) {
                        val x=Tracked(indices)
                        try { println("Byte:${byteSlice(byteArrayOf(1,2,3),x).contentToString()}:${x.trace}") }
                        catch(e:IndexOutOfBoundsException) { println("Byte:bounds:${x.trace}") }
                        catch(e:NoSuchMethodError) { println("Byte:missing") }
                    }
                    for (indices in listOf(listOf(2,0,2),emptyList(),listOf(-1),listOf(3))) {
                        val x=Tracked(indices)
                        try { println("Char:${charSlice(charArrayOf('a','b','c'),x).contentToString()}:${x.trace}") }
                        catch(e:IndexOutOfBoundsException) { println("Char:bounds:${x.trace}") }
                        catch(e:NoSuchMethodError) { println("Char:missing") }
                    }
                    for (indices in listOf(listOf(2,0,2),emptyList(),listOf(-1),listOf(3))) {
                        val x=Tracked(indices)
                        try { println("Boolean:${booleanSlice(booleanArrayOf(true,false,true),x).contentToString()}:${x.trace}") }
                        catch(e:IndexOutOfBoundsException) { println("Boolean:bounds:${x.trace}") }
                        catch(e:NoSuchMethodError) { println("Boolean:missing") }
                    }
                    for (indices in listOf(listOf(2,0,2),emptyList(),listOf(-1),listOf(3))) {
                        val x=Tracked(indices)
                        try { println("Double:${doubleSlice(doubleArrayOf(1.0,2.0,3.0),x).contentToString()}:${x.trace}") }
                        catch(e:IndexOutOfBoundsException) { println("Double:bounds:${x.trace}") }
                        catch(e:NoSuchMethodError) { println("Double:missing") }
                    }
                    for (indices in listOf(listOf(2,0,2),emptyList(),listOf(-1),listOf(3))) {
                        val x=Tracked(indices)
                        try { println("Float:${floatSlice(floatArrayOf(1f,2f,3f),x).contentToString()}:${x.trace}") }
                        catch(e:IndexOutOfBoundsException) { println("Float:bounds:${x.trace}") }
                        catch(e:NoSuchMethodError) { println("Float:missing") }
                    }
                }
                """
            let expected = "Int:[3, 1, 3]:[size, iterator, hasNext, next:2, hasNext, next:0, hasNext, next:2, hasNext]\nInt:[]:[size, iterator, hasNext]\nInt:bounds:[size, iterator, hasNext, next:-1]\nInt:bounds:[size, iterator, hasNext, next:3]\nLong:[3, 1, 3]:[size, iterator, hasNext, next:2, hasNext, next:0, hasNext, next:2, hasNext]\nLong:[]:[size, iterator, hasNext]\nLong:bounds:[size, iterator, hasNext, next:-1]\nLong:bounds:[size, iterator, hasNext, next:3]\nShort:[3, 1, 3]:[size, iterator, hasNext, next:2, hasNext, next:0, hasNext, next:2, hasNext]\nShort:[]:[size, iterator, hasNext]\nShort:bounds:[size, iterator, hasNext, next:-1]\nShort:bounds:[size, iterator, hasNext, next:3]\nByte:[3, 1, 3]:[size, iterator, hasNext, next:2, hasNext, next:0, hasNext, next:2, hasNext]\nByte:[]:[size, iterator, hasNext]\nByte:bounds:[size, iterator, hasNext, next:-1]\nByte:bounds:[size, iterator, hasNext, next:3]\nChar:[c, a, c]:[size, iterator, hasNext, next:2, hasNext, next:0, hasNext, next:2, hasNext]\nChar:[]:[size, iterator, hasNext]\nChar:bounds:[size, iterator, hasNext, next:-1]\nChar:bounds:[size, iterator, hasNext, next:3]\nBoolean:[true, true, true]:[size, iterator, hasNext, next:2, hasNext, next:0, hasNext, next:2, hasNext]\nBoolean:[]:[size, iterator, hasNext]\nBoolean:bounds:[size, iterator, hasNext, next:-1]\nBoolean:bounds:[size, iterator, hasNext, next:3]\nDouble:[3.0, 1.0, 3.0]:[size, iterator, hasNext, next:2, hasNext, next:0, hasNext, next:2, hasNext]\nDouble:[]:[size, iterator, hasNext]\nDouble:bounds:[size, iterator, hasNext, next:-1]\nDouble:bounds:[size, iterator, hasNext, next:3]\nFloat:[3.0, 1.0, 3.0]:[size, iterator, hasNext, next:2, hasNext, next:0, hasNext, next:2, hasNext]\nFloat:[]:[size, iterator, hasNext]\nFloat:bounds:[size, iterator, hasNext, next:-1]\nFloat:bounds:[size, iterator, hasNext, next:3]\n"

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
                let name = "primitive-index-slice-\(index)" + (mode == .jvmJar ? ".jar" : "")
                let (generated, exit, diagnostics) = try m22Build(root: root,
                    sources: [("Consumer.kt", consumer)], name: name, mode: mode, classpath: classpath)
                try #require(exit == 0, "\(diagnostics.map(\.message))")
                let cp = [generated.path, app.path, ownStdlib.path].joined(separator: ":")
                let result = try java(["-Xverify:all", "-cp", cp, "OracleKt"])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout == expected)
                #expect(result.stderr.isEmpty)
                let listing = try jvmTool("javap", ["-c", "-p", "-s", "-classpath", cp, "indexslice.ConsumerKt"], root: root)
                try #require(listing.exitCode == 0, "\(listing.stderr)")
                for kind in ["I", "J", "S", "B", "C", "Z", "D", "F"] {
                    #expect(listing.stdout.contains("Method kotlin/collections/ArraysKt.sliceArray:([\(kind)Ljava/util/Collection;)[\(kind)"))
                }
            }
        }
    }
}
#endif
