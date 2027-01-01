#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension BundledStdlibTemplateTests {
    @Test
    func jvmPrimitiveArrayHigherOrderFunctionsUseOneInlineSource() throws {
        let manifest = try JVMStdlibCatalog.manifest()
        let path = "kotlin/collections/PrimitiveArrayHigherOrderFunctions.kt.tmpl"
        let entry = try #require(manifest.declarations.first { $0.path == path })
        #expect(entry.virtualPath == "<kswiftk-jvm>/m20-primitive-array-higher-order-inline.kt")
        #expect(entry.excludeFromStdlibBuild)
        #expect(entry.legacyInlineBodyOnly == true)
        #expect(entry.runtimeFacade == nil)
        let contents = try JVMStdlibCatalog.readDeclaration(entry)
        let directory = try JVMStdlibCatalog.resourceRoot().appendingPathComponent("jvm/kotlin/collections")
        let sources = try JVMStdlibCatalog.platformImplementationSources(at: directory)
        let output = directory.appendingPathComponent("PrimitiveArrayHigherOrderFunctions.kt").path
        #expect(sources.filter { $0.path == output }.map(\.contents) == [contents])

        let text = String(decoding: contents, as: UTF8.self)
        #expect(text.hasPrefix("@file:kotlin.jvm.JvmName(\"CollectionsKt\")\npackage kotlin.collections\n"))
        let functions = text.split(separator: "\n").filter { $0.hasPrefix("inline ") }
        #expect(functions.count == 204)
        let signed = ["Byte", "Short", "Int", "Long", "Float", "Double", "Boolean", "Char"]
        let unsigned = ["UByte", "UShort", "UInt", "ULong"]
        for type in signed + unsigned {
            let prefix = "kotlin.\(type)Array."
            let overloads = functions.filter { $0.contains(prefix) }
            #expect(overloads.count == 17)
            let result = unsigned.contains(type) ? "UInt" : "Int"
            let sumBy = "inline fun \(prefix)sumBy(selector: (\(type)) -> \(result)): \(result) "
            #expect(overloads.filter { $0.hasPrefix(sumBy) }.count == 1)
            #expect(overloads.filter { $0.contains("\(prefix)zip(") }.count == 4)
        }
    }
}
#endif
