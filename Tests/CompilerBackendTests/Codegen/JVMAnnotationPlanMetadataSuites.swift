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

struct JVMMetadataAnnotationClassIDTests {
    @Test
    func classLiteralsPreserveNamesAndDimensions() throws {
        let cases = [
            ("B", "kotlin/Byte", 0), ("S", "kotlin/Short", 0), ("C", "kotlin/Char", 0),
            ("I", "kotlin/Int", 0), ("J", "kotlin/Long", 0), ("F", "kotlin/Float", 0),
            ("D", "kotlin/Double", 0), ("Z", "kotlin/Boolean", 0), ("V", "kotlin/Unit", 0),
            ("Ljava/lang/String;", "kotlin/String", 0), ("[[Ljava/lang/String;", "kotlin/String", 2),
            ("[I", "kotlin/Int", 1), ("[[V", "kotlin/Unit", 2),
            ("[[Lpkg/Outer$Inner$Nested;", "pkg/Outer.Inner.Nested", 2),
            ("Lpkg/外$内;", "pkg/外.内", 0),
            ("Lpkg/C$\u{200D}$D;", "pkg/C.\u{200D}.D", 0),
            ("Lpkg/C$\u{301}$D;", "pkg/C$\u{301}.D", 0),
            ("L;", "", 0), ("Lpkg/C;tail;", "pkg/C;tail", 0),
            (String(repeating: "[", count: 256) + "I", "kotlin/Int", 256),
        ]
        for (descriptor, name, dimensions) in cases {
            let actual = try JVMMetadata.annotationClassID(descriptor, use: .classLiteral)
            #expect(actual.name.utf8.elementsEqual(name.utf8), "\(descriptor)")
            #expect(actual.dimensions == dimensions, "\(descriptor)")
        }
    }

    @Test
    func unsupportedDescriptorTakesPrecedenceOverArrayUse() {
        let cases = ["", "[", "II", "Lpkg/C", "L\u{301};", "Lpkg/C\u{600};", "[\u{301}I", "[Q"]
        let uses: [JVMMetadataAnnotationClassIDUse] = [.annotation, .enumEntry, .classLiteral]
        for descriptor in cases {
            for use in uses {
                #expect {
                    try JVMMetadata.annotationClassID(descriptor, use: use)
                } throws: { error in
                    error is JVMEmissionError && String(describing: error) == "Unsupported JVM metadata class literal descriptor: " + descriptor
                }
            }
        }
    }

    @Test
    func typeAliasMetadataEmitsResolvedClassIDs() throws {
        let annotation = JVMAnnotation(descriptor: "Lpkg/Outer$Mark;", values: [
            ("nested", .annotation(JVMAnnotation(descriptor: "Lpkg/Outer$Nested;"))),
            ("mode", .enumEntry("Lpkg/Outer$Mode;", "VALUE")),
            ("literal", .classType("[[Lpkg/Outer$Literal;")),
        ])
        let pool = JVMConstantPool()
        _ = try JVMMetadata.annotation(program(with: annotation), pool: pool)
        var encodedPool = JVMBytes()
        pool.write(to: &encodedPool)
        let rawPool = try JVMRawConstantPool.parse(Array(encodedPool.data), at: 0).pool
        let names = Set((1 ..< rawPool.count).compactMap(rawPool.utf8))
        #expect(names.isSuperset(of: ["pkg/Outer.Mark", "pkg/Outer.Nested", "pkg/Outer.Mode", "pkg/Outer.Literal"]))
    }

    @Test
    func metadataSelectsDiagnosticsForAnnotationAndEnumArrays() {
        let cases: [(JVMAnnotation, String)] = [
            (JVMAnnotation(descriptor: "[Lpkg/Mark;"), "Invalid JVM annotation class descriptor."),
            (JVMAnnotation(descriptor: "Lpkg/Mark;", values: [
                ("nested", .annotation(JVMAnnotation(descriptor: "[Lpkg/Nested;"))),
            ]), "Invalid JVM annotation class descriptor."),
            (JVMAnnotation(descriptor: "Lpkg/Mark;", values: [
                ("value", .enumEntry("[Lpkg/Mode;", "VALUE")),
            ]), "Invalid JVM metadata enum descriptor."),
        ]
        for (annotation, message) in cases {
            #expect {
                try JVMMetadata.annotation(program(with: annotation), pool: JVMConstantPool())
            } throws: { error in
                error is JVMEmissionError && String(describing: error) == message
            }
        }
    }

    private func program(with annotation: JVMAnnotation) -> JVMProgram {
        var program = JVMProgram(
            internalClassName: "TestKt", sourceFileName: "Test.kt", functions: [],
            hasMain: false, moduleName: "test"
        )
        program.typeAliases = [JVMTypeAlias(
            name: "Alias", modifiers: [], typeParameters: [],
            underlyingType: .named("kotlin/String", [], nullable: false),
            annotations: [annotation]
        )]
        return program
    }
}

struct JVMPropertySignatureScalarPlanTests {
    @Test func allPropertyFactsPreserveFieldPrecedenceAndAccessorFlags() throws {
        for mask in 0 ..< 128 {
            let facts = (0 ..< 7).map { mask & (1 << $0) != 0 }
            let plan = try #require(LeanJVMPropertySignature.plan(
                hasDelegateField: facts[0],
                hasBackingField: facts[1],
                hasRelocatedField: facts[2],
                isConst: facts[3],
                hasAnnotationsMethod: facts[4],
                hasGetter: facts[5],
                hasSetterReference: facts[6]
            ))
            let expectedField = facts[0] ? 1 : facts[1] ? 2 : facts[2] ? 3 : facts[3] ? 4 : 0
            #expect(Int(plan.fieldSource.rawValue) == expectedField)
            #expect(plan.emitAnnotationsMethod == facts[4])
            #expect(plan.emitGetter == (!facts[3] && facts[5]))
            #expect(plan.emitSetter == facts[6])
        }
    }
}
