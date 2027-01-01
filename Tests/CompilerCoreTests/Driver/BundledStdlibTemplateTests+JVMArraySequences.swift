#if canImport(Testing)
import Foundation
@testable import CompilerCore
import Testing

extension BundledStdlibTemplateTests {
    @Test
    func jvmArraySequenceTemplatePreservesPrimitiveIteratorOrder() throws {
        let path = "kotlin/collections/Arrays.kt.tmpl"
        let template = try JVMStdlibCatalog.read(path)
        let outputs = try BundledStdlibTemplate.expand(template, at: path)
        #expect(outputs.map(\.relativePath) == ["kotlin/collections/Arrays"])
        let bytes = try #require(outputs.first?.contents)
        let declarations = String(decoding: bytes, as: UTF8.self).split(separator: "\n").filter {
            $0.hasPrefix("public fun ") && $0.contains("Array.asSequence():")
        }
        let types = ["Int", "Long", "Float", "Double", "Boolean", "Char", "Byte", "Short"]
        #expect(declarations.map(String.init) == types.map {
            "public fun \($0)Array.asSequence(): Sequence<\($0)> {"
        })
    }
}
#endif
