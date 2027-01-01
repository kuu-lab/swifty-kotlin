#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func primitiveRangeArraySlicingUsesOrdinaryJvmFacade(mode: EmitMode) throws {
        let ownStdlib = try ownStdlibLibrary()
        let runtime = try m11Runtime().components(separatedBy: ":")
        try withWorkspace { root in
            let consumer = #"""
                package sliceconsumer
                fun ints(values:IntArray,indices:IntRange):IntArray=values.sliceArray(indices)
                fun bytes(values:ByteArray,indices:IntRange):ByteArray=values.sliceArray(indices)
                fun shorts(values:ShortArray,indices:IntRange):ShortArray=values.sliceArray(indices)
                fun longs(values:LongArray,indices:IntRange):LongArray=values.sliceArray(indices)
                fun chars(values:CharArray,indices:IntRange):CharArray=values.sliceArray(indices)
                fun booleans(values:BooleanArray,indices:IntRange):BooleanArray=values.sliceArray(indices)
                fun floats(values:FloatArray,indices:IntRange):FloatArray=values.sliceArray(indices)
                fun doubles(values:DoubleArray,indices:IntRange):DoubleArray=values.sliceArray(indices)
                """#
            let oracle = #"""
                import sliceconsumer.*
                private fun check(name:String, body:()->Unit) { try { body() } catch(e:NoSuchMethodError) { println("missing:$name") } }
                private fun bounds(body:()->Unit):String { try { body(); return "unexpected" } catch(e:IndexOutOfBoundsException) { return "bounds" } catch(e:IllegalArgumentException) { return "argument" } }
                fun main() {
                    check("ints") {
                        val values = intArrayOf(1,2,3,4)
                        val middle = ints(values,1..2)
                        println("ints:${middle.toList()}")
                        println("copy:${ints(values,0..3) !== values}")
                        println("empty:${ints(values,-1..-2).size}:${ints(values,99..98).size}")
                        println("bounds:${bounds { ints(values,-1..1) }}:${bounds { ints(values,1..4) }}")
                    }
                    check("bytes") {
                        val values = byteArrayOf(-128,0,127,-1)
                        val middle = bytes(values,1..2)
                        println("bytes:${middle.toList()}")
                        println("copy:${bytes(values,0..3) !== values}")
                        println("empty:${bytes(values,-1..-2).size}:${bytes(values,99..98).size}")
                        println("bounds:${bounds { bytes(values,-1..1) }}:${bounds { bytes(values,1..4) }}")
                    }
                    check("shorts") {
                        val values = shortArrayOf(Short.MIN_VALUE,0,Short.MAX_VALUE,-1)
                        val middle = shorts(values,1..2)
                        println("shorts:${middle.toList()}")
                        println("copy:${shorts(values,0..3) !== values}")
                        println("empty:${shorts(values,-1..-2).size}:${shorts(values,99..98).size}")
                        println("bounds:${bounds { shorts(values,-1..1) }}:${bounds { shorts(values,1..4) }}")
                    }
                    check("longs") {
                        val values = longArrayOf(Long.MIN_VALUE,0L,Long.MAX_VALUE,-1L)
                        val middle = longs(values,1..2)
                        println("longs:${middle.toList()}")
                        println("copy:${longs(values,0..3) !== values}")
                        println("empty:${longs(values,-1..-2).size}:${longs(values,99..98).size}")
                        println("bounds:${bounds { longs(values,-1..1) }}:${bounds { longs(values,1..4) }}")
                    }
                    check("chars") {
                        val values = charArrayOf('a','\u0000','\uD83D','\uDE00')
                        val middle = chars(values,1..2)
                        println("chars:${middle.map { it.code }}")
                        println("copy:${chars(values,0..3) !== values}")
                        println("empty:${chars(values,-1..-2).size}:${chars(values,99..98).size}")
                        println("bounds:${bounds { chars(values,-1..1) }}:${bounds { chars(values,1..4) }}")
                    }
                    check("booleans") {
                        val values = booleanArrayOf(true,false,true,false)
                        val middle = booleans(values,1..2)
                        println("booleans:${middle.toList()}")
                        println("copy:${booleans(values,0..3) !== values}")
                        println("empty:${booleans(values,-1..-2).size}:${booleans(values,99..98).size}")
                        println("bounds:${bounds { booleans(values,-1..1) }}:${bounds { booleans(values,1..4) }}")
                    }
                    check("floats") {
                        val values = floatArrayOf(1.0f,-0.0f,Float.NaN,Float.POSITIVE_INFINITY)
                        val middle = floats(values,1..2)
                        println("floats:${middle.map { it.toRawBits() }}")
                        println("copy:${floats(values,0..3) !== values}")
                        println("empty:${floats(values,-1..-2).size}:${floats(values,99..98).size}")
                        println("bounds:${bounds { floats(values,-1..1) }}:${bounds { floats(values,1..4) }}")
                    }
                    check("doubles") {
                        val values = doubleArrayOf(1.0,-0.0,Double.NaN,Double.POSITIVE_INFINITY)
                        val middle = doubles(values,1..2)
                        println("doubles:${middle.map { it.toRawBits() }}")
                        println("copy:${doubles(values,0..3) !== values}")
                        println("empty:${doubles(values,-1..-2).size}:${doubles(values,99..98).size}")
                        println("bounds:${bounds { doubles(values,-1..1) }}:${bounds { doubles(values,1..4) }}")
                    }
                }
                """#
            let expected = "ints:[2, 3]\ncopy:true\nempty:0:0\nbounds:bounds:bounds\nbytes:[0, 127]\ncopy:true\nempty:0:0\nbounds:bounds:bounds\nshorts:[0, 32767]\ncopy:true\nempty:0:0\nbounds:bounds:bounds\nlongs:[0, 9223372036854775807]\ncopy:true\nempty:0:0\nbounds:bounds:bounds\nchars:[0, 55357]\ncopy:true\nempty:0:0\nbounds:bounds:bounds\nbooleans:[false, true]\ncopy:true\nempty:0:0\nbounds:bounds:bounds\nfloats:[-2147483648, 2143289344]\ncopy:true\nempty:0:0\nbounds:bounds:bounds\ndoubles:[-9223372036854775808, 9221120237041090560]\ncopy:true\nempty:0:0\nbounds:bounds:bounds\n"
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
                let name = "primitive-slices-\(index)" + (mode == .jvmJar ? ".jar" : "")
                let (generated, exit, diagnostics) = try m22Build(root: root,
                    sources: [("Consumer.kt", consumer)], name: name, mode: mode, classpath: classpath)
                try #require(exit == 0, "\(diagnostics.map(\.message))")
                let cp = [generated.path, app.path, ownStdlib.path].joined(separator: ":")
                let result = try java(["-Xverify:all", "-cp", cp, "OracleKt"])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout == expected)
                #expect(result.stderr.isEmpty)
                let listing = try jvmTool("javap", ["-c", "-p", "-s", "-classpath", cp, "sliceconsumer.ConsumerKt"], root: root)
                try #require(listing.exitCode == 0, "\(listing.stderr)")
                for descriptor in ["I", "B", "S", "J", "C", "Z", "F", "D"] {
                    #expect(listing.stdout.contains("Method kotlin/collections/ArraysKt.sliceArray:([\(descriptor)Lkotlin/ranges/IntRange;)[\(descriptor)"))
                }
            }
        }
    }
}
#endif
