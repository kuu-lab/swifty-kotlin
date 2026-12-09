#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension RuntimeReflectionMetadataEmitterTests {
    @Test(arguments: 0 ..< 8)
    func reflectionSerializationPreservesEveryFinalWordLength(remainder: Int) {
        let name = String(repeating: "x", count: 7 + remainder) + "Z"
        let record = MetadataRecord(kind: .class, mangledName: "type", fqName: name)
        let data = RuntimeReflectionMetadataEmitter.serialize([record])

        #expect(data.count == 48 + name.utf8.count)
        #expect(data.suffix(name.utf8.count).elementsEqual(name.utf8))
    }
}
#endif
