#if canImport(Testing)
import Foundation
@testable import CompilerCore
import Testing

extension BundledStdlibTemplateTests {
    @Test
    func primitiveConversionTemplatePreservesOverloadsAndUnsignedOptIns() throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        let path = "__bundled_kotlin/collections/ArrayConversionsPrimitives.kt"
        let source = try #require(sources.first { $0.path == path })
        let text = String(decoding: source.contents, as: UTF8.self)
        let types = ["Int", "Long", "Short", "Byte", "Char", "Boolean", "Double", "Float", "UByte", "UShort", "UInt", "ULong"]
        let declarations = text.components(separatedBy: "\n\n").filter { $0.contains("public fun ") }
        #expect(declarations.count == 83)
        for type in types {
            let optIn = type.hasPrefix("U") ? "@ExperimentalUnsignedTypes\n" : ""
            let array = "\(type)Array"
            let conversion = "\(optIn)public fun List<\(type)>.to\(array)(): \(array)"
            #expect(declarations.contains { $0.hasPrefix(conversion) } == (type != "UInt"))
            #expect(text.contains("\(optIn)public fun \(array).sliceArray(indices: Collection<Int>): \(array)"))
            #expect(text.contains("\(optIn)public fun \(array).sliceArray(indices: IntRange): \(array)"))
            #expect(text.contains("\(optIn)public fun \(array).reversedArray(): \(array)"))
            #expect(text.contains("@Suppress(\"UNCHECKED_CAST\")\n\(optIn)public fun \(array).toTypedArray(): Array<\(type)>"))
            #expect(text.contains("public fun \(array).reverse()"))
            #expect(text.contains("public fun \(array).reversed(): List<\(type)>"))
        }
    }
}
#endif
