#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func collectionPrimitiveArrayConversionsUseOrdinaryJvmFacade(mode: EmitMode) throws {
        let ownStdlib = try ownStdlibLibrary()
        let runtime = try m11Runtime().components(separatedBy: ":")
        try withWorkspace { root in
            let consumer = #"""
                package primitiveconsumer
                fun chars(values: Collection<Char>): CharArray = values.toCharArray()
                fun shorts(values: Collection<Short>): ShortArray = values.toShortArray()
                fun doubles(values: Collection<Double>): DoubleArray = values.toDoubleArray()
                """#
            let oracle = #"""
                import primitiveconsumer.*
                fun main() {
                    println(chars(listOf('a','\u0000','\uD83D','\uDE00','\uFFFF')).map { it.code })
                    println(chars(emptyList()).size)
                    println(chars(object:AbstractCollection<Char>() {
                        override val size:Int get()=3
                        override fun iterator():Iterator<Char> = listOf('z','a','z').iterator()
                    }).concatToString())
                    println(shorts(listOf(Short.MIN_VALUE,0,Short.MAX_VALUE)).toList())
                    println(shorts(emptyList()).size)
                    println(shorts(object:AbstractCollection<Short>() {
                        override val size:Int get()=3
                        override fun iterator():Iterator<Short> = listOf<Short>(3,-1,3).iterator()
                    }).toList())
                    println(doubles(listOf(Double.NEGATIVE_INFINITY,-0.0,0.0,Double.POSITIVE_INFINITY,Double.NaN)).map { it.toRawBits() })
                    println(doubles(emptyList()).size)
                    println(doubles(object:AbstractCollection<Double>() {
                        override val size:Int get()=3
                        override fun iterator():Iterator<Double> = listOf(1.5,-2.25,1.5).iterator()
                    }).toList())
                }
                """#
            let expected = "[97, 0, 55357, 56832, 65535]\n0\nzaz\n[-32768, 0, 32767]\n0\n[3, -1, 3]\n[-4503599627370496, -9223372036854775808, 0, 9218868437227405312, 9221120237041090560]\n0\n[1.5, -2.25, 1.5]\n"
            try consumer.write(to: root.appendingPathComponent("TypedConsumer.kt"), atomically: true, encoding: .utf8)
            try oracle.write(to: root.appendingPathComponent("TypedOracle.kt"), atomically: true, encoding: .utf8)
            let reference = root.appendingPathComponent("reference.jar")
            let referenceBuild = try jvmTool("kotlinc", ["TypedConsumer.kt", "-cp", runtime.joined(separator: ":"), "-d", reference.path], root: root)
            try #require(referenceBuild.exitCode == 0, "\(referenceBuild.stderr)")
            let app = root.appendingPathComponent("oracle.jar")
            let oracleBuild = try jvmTool("kotlinc", ["TypedOracle.kt", "-cp", reference.path, "-d", app.path], root: root)
            try #require(oracleBuild.exitCode == 0, "\(oracleBuild.stderr)")
            for classpath in [runtime, [ownStdlib.path]] {
                let result = try java(["-Xverify:all", "-cp", ([reference.path, app.path] + classpath).joined(separator: ":"), "TypedOracleKt"])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout == expected)
                #expect(result.stderr.isEmpty)
            }
            for (index, classpath) in [runtime, [ownStdlib.path]].enumerated() {
                let name = "primitive-arrays-\(index)" + (mode == .jvmJar ? ".jar" : "")
                let (generated, exit, diagnostics) = try m22Build(root: root,
                    sources: [("TypedConsumer.kt", consumer)], name: name, mode: mode, classpath: classpath)
                try #require(exit == 0, "\(diagnostics.map(\.message))")
                let cp = [generated.path, app.path, ownStdlib.path].joined(separator: ":")
                let result = try java(["-Xverify:all", "-cp", cp, "TypedOracleKt"])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout == expected)
                #expect(result.stderr.isEmpty)
                let listing = try jvmTool("javap", ["-c", "-p", "-s", "-classpath", cp, "primitiveconsumer.TypedConsumerKt"], root: root)
                try #require(listing.exitCode == 0, "\(listing.stderr)")
                #expect(listing.stdout.contains("Method kotlin/collections/CollectionsKt.toCharArray:(Ljava/util/Collection;)[C"))
                #expect(listing.stdout.contains("Method kotlin/collections/CollectionsKt.toShortArray:(Ljava/util/Collection;)[S"))
                #expect(listing.stdout.contains("Method kotlin/collections/CollectionsKt.toDoubleArray:(Ljava/util/Collection;)[D"))
            }
        }
    }
}
#endif
