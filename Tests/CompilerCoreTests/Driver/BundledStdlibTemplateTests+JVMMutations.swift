#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension BundledStdlibTemplateTests {
    @Test
    func jvmArrayMutationsRetainTheDeclarationAndImplementation() throws {
        let manifest = try JVMStdlibCatalog.manifest()
        let entry = try #require(manifest.declarations.first { $0.path == "kotlin/collections/ArrayMutations.kt.tmpl" })
        #expect(entry.virtualPath == "<kswiftk-jvm>/array-mutations.kt")
        #expect(entry.runtimeFacade == "kotlin/collections/ArraysKt")
        #expect(entry.excludeFromStdlibBuild)
        let contents = try JVMStdlibCatalog.readDeclaration(entry)
        let directory = try JVMStdlibCatalog.resourceRoot().appendingPathComponent("jvm/kotlin/collections")
        let implementation = try JVMStdlibCatalog.platformImplementationSources(at: directory)
        let path = directory.appendingPathComponent("ArrayMutations.kt").path
        #expect(implementation.filter { $0.path == path }.map(\.contents) == [contents])
        let lines = String(decoding: contents, as: UTF8.self).split(separator: "\n")
        for type in ["Byte", "Short", "Int", "Long", "Float", "Double", "Char", "Boolean"] {
            for method in ["fill", "copyInto", "copyOf", "copyOfRange"] {
                let count = lines.filter { $0.contains("fun \(type)Array.\(method)(") }.count
                #expect(count == (method == "copyOf" ? 2 : 1))
            }
        }
        #expect(lines.filter { $0.contains("Array.plus(") } == [
            "public operator fun IntArray.plus(element: Int): IntArray {",
            "public operator fun IntArray.plus(elements: IntArray): IntArray {",
        ])
        #expect(lines.filter { $0.contains("Array.slice(") } == [
            "public fun FloatArray.slice(indices: IntRange): List<Float> {",
        ])
    }

    @Test
    func jvmPrimitiveSpreadsKeepTheirIndividualPathsAndBodies() throws {
        let directory = try JVMStdlibCatalog.resourceRoot().appendingPathComponent("jvm/kotlin/jvm/internal")
        let sources = try JVMStdlibCatalog.platformImplementationSources(at: directory)
        let builders = sources.filter { $0.path.hasSuffix("SpreadBuilder.kt") && !$0.path.hasSuffix("/SpreadBuilder.kt") }
        let types = ["Boolean", "Byte", "Char", "Double", "Float", "Int", "Long", "Short"]
        #expect(builders.map(\.path) == types.map { directory.appendingPathComponent("\($0)SpreadBuilder.kt").path })
        for (source, type) in zip(builders, types) {
            let expected = """
            package kotlin.jvm.internal
            class \(type)SpreadBuilder(initialSize: Int): PrimitiveSpreadBuilder<\(type)Array>(initialSize) {
                private val values = \(type)Array(initialSize)
                protected override fun getSize(value: \(type)Array): Int = value.size
                fun add(value: \(type)) { values[position++] = value }
                fun toArray(): \(type)Array = toArray(values, \(type)Array(size()))
            }

            """
            #expect(source.contents == Data(expected.utf8))
        }
    }
}
#endif
