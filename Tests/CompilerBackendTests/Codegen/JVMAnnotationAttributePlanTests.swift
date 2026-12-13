@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

struct JVMAnnotationAttributePlanTests {
    private func typeParameter(_ annotations: [JVMAnnotation] = []) -> JVMTypeParameter {
        JVMTypeParameter(id: 0, name: "T", variance: 2, bounds: [], signature: "", annotations: annotations)
    }

    private func expectLimit(
        _ message: String,
        sourceLocation: Testing.SourceLocation = #_sourceLocation,
        performing operation: () throws -> Void
    ) {
        let error = #expect(throws: JVMEmissionError.self, sourceLocation: sourceLocation) { try operation() }
        #expect(error?.description == message, sourceLocation: sourceLocation)
    }

    @Test func declarationAttributeOrderAndMetadataPrefix() throws {
        let pool = JVMConstantPool()
        let first = JVMAnnotation(descriptor: "LFirst;", visible: false)
        let second = JVMAnnotation(descriptor: "LSecond;")
        let deprecated = JVMAnnotation(descriptor: "Lkotlin/Deprecated;", visible: false)
        let fourth = JVMAnnotation(descriptor: "LFourth;")
        var metadata = JVMBytes()
        metadata.u2(1)
        metadata.data.append(try JVMAnnotations.annotation(.init(descriptor: "Lkotlin/Metadata;"), pool: pool))

        let attributes = try JVMAnnotations.attributes([first, second, deprecated, fourth], metadata: metadata.data, pool: pool)
        #expect(attributes.map(\.0) == (try ["Deprecated", "RuntimeVisibleAnnotations", "RuntimeInvisibleAnnotations"].map { try pool.utf8($0) }))
        try #require(attributes.map(\.0) == [2, 5, 8])
        #expect(attributes[0].1.isEmpty)

        var visible = JVMBytes()
        visible.u2(3)
        visible.data.append(metadata.data.dropFirst(2))
        visible.data.append(try JVMAnnotations.annotation(second, pool: pool))
        visible.data.append(try JVMAnnotations.annotation(fourth, pool: pool))
        #expect(attributes[1].1 == visible.data)

        var invisible = JVMBytes()
        invisible.u2(2)
        invisible.data.append(try JVMAnnotations.annotation(first, pool: pool))
        invisible.data.append(try JVMAnnotations.annotation(deprecated, pool: pool))
        #expect(attributes[2].1 == invisible.data)
    }

    @Test func declarationCountsIncludeMetadataOnlyInTheVisibleGroup() throws {
        let pool = JVMConstantPool()
        let annotation = JVMAnnotation(descriptor: "LMark;")
        let visible = Array(repeating: annotation, count: 65_535)
        let attributes = try JVMAnnotations.attributes(visible, pool: pool)
        try #require(attributes.count == 1)
        #expect(attributes[0].1.prefix(2) == Data([0xff, 0xff]))
        #expect(attributes[0].1.count == 2 + 4 * 65_535)

        let metadata = Data([0, 1, 0, 1, 0, 0])
        expectLimit("Annotation count exceeds JVM limits.") {
            _ = try JVMAnnotations.attributes(visible, metadata: metadata, pool: pool)
        }
        let metadataOnly = try JVMAnnotations.attributes([], metadata: metadata, deprecated: true, pool: pool)
        #expect(metadataOnly.map(\.0) == (try ["Deprecated", "RuntimeVisibleAnnotations"].map { try pool.utf8($0) }))
        #expect(metadataOnly.map(\.1) == [Data(), metadata])
    }

    @Test func visiblePayloadFailurePrecedesInvisibleCountOverflow() {
        let bad = JVMAnnotation(descriptor: "LBad;", values: [("value", .constant(.null))])
        let invisible = Array(repeating: JVMAnnotation(descriptor: "LHidden;", visible: false), count: 65_536)
        expectLimit("Annotation values cannot be null.") {
            _ = try JVMAnnotations.attributes(invisible + [bad], pool: JVMConstantPool())
        }
        expectLimit("Annotation count exceeds JVM limits.") {
            let visible = Array(repeating: JVMAnnotation(descriptor: "LMark;"), count: 65_535)
            _ = try JVMAnnotations.attributes([bad] + visible, pool: JVMConstantPool())
        }
    }

    @Test func typeParameterOrderAndIndex255() throws {
        let pool = JVMConstantPool()
        let hidden = JVMAnnotation(descriptor: "LHidden;", visible: false)
        let first = JVMAnnotation(descriptor: "LFirst;")
        let second = JVMAnnotation(descriptor: "LSecond;")
        let parameters = [typeParameter([hidden, first])] + Array(repeating: typeParameter(), count: 254)
            + [typeParameter([second, first, hidden]), typeParameter()]
        let attributes = try JVMAnnotations.typeParameterAttributes(parameters, targetType: 0x01, pool: pool)
        #expect(attributes.map(\.0) == (try ["RuntimeVisibleTypeAnnotations", "RuntimeInvisibleTypeAnnotations"].map { try pool.utf8($0) }))
        #expect(attributes.map(\.0) == [3, 5])
        #expect(attributes.map(\.1) == [
            Data([0, 3, 1, 0, 0, 0, 1, 0, 0, 1, 255, 0, 0, 2, 0, 0, 1, 255, 0, 0, 1, 0, 0]),
            Data([0, 2, 1, 0, 0, 0, 4, 0, 0, 1, 255, 0, 0, 4, 0, 0]),
        ])
    }

    @Test func typeParameterCountAndIndexErrorsKeepTheirPositions() {
        let mark = JVMAnnotation(descriptor: "LMark;")
        let bad = JVMAnnotation(descriptor: "LBad;", values: [("value", .constant(.null))])
        let empty = Array(repeating: typeParameter(), count: 256)
        expectLimit("Annotated JVM type parameter index exceeds the classfile limit.") {
            _ = try JVMAnnotations.typeParameterAttributes(empty + [typeParameter([bad])], targetType: 0, pool: JVMConstantPool())
        }
        expectLimit("Annotation values cannot be null.") {
            let parameters = [typeParameter([bad])] + empty.dropFirst() + [typeParameter([mark])]
            _ = try JVMAnnotations.typeParameterAttributes(parameters, targetType: 0, pool: JVMConstantPool())
        }
        expectLimit("Type parameter annotation count exceeds JVM limits.") {
            let parameter = typeParameter(Array(repeating: mark, count: 65_536))
            _ = try JVMAnnotations.typeParameterAttributes(empty + [parameter], targetType: 0, pool: JVMConstantPool())
        }
    }
}
