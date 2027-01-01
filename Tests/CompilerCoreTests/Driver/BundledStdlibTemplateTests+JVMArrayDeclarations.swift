#if canImport(Testing)
import Foundation
@testable import CompilerCore
import Testing

extension BundledStdlibTemplateTests {
    @Test
    func jvmArrayDeclarationTemplatesPreserveCarrierSignatures() throws {
        let declarations = try JVMStdlibCatalog.manifest().declarations
        func source(_ name: String) throws -> String {
            let path = "declarations/\(name).kt.tmpl"
            let entry = try #require(declarations.first { $0.path == path })
            return String(decoding: try JVMStdlibCatalog.readDeclaration(entry), as: UTF8.self)
        }
        let utilities = try source("ArrayUtilities")
        #expect(!utilities.contains("BooleanArray.sort"))
        let sums = utilities.split(separator: "\n").filter { $0.contains("Array.sum()") }
        #expect(sums.map(String.init) == [
            "public fun ByteArray.sum(): Int = null!!",
            "public fun ShortArray.sum(): Int = null!!",
            "public fun IntArray.sum(): Int = null!!",
            "public fun LongArray.sum(): Long = null!!",
            "public fun FloatArray.sum(): Float = null!!",
            "public fun DoubleArray.sum(): Double = null!!",
        ])

        let components = try source("ArrayComponents")
        let elementAt = try source("ArrayElementAtOrNull")
        let isEmpty = try source("ArrayIsEmptyInline")
        for type in ["Byte", "Short", "Int", "Long", "Float", "Double", "Boolean", "Char"] {
            for index in 1 ... 5 {
                #expect(components.contains("\(type)Array.component\(index)(): \(type) = this[\(index - 1)]"))
            }
            #expect(elementAt.contains("\(type)Array.elementAtOrNull(index: Int): \(type)?"))
            #expect(isEmpty.contains("kotlin.\(type)Array.isEmpty(): Boolean = this.size == 0"))
        }
    }
}
#endif
