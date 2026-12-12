@testable import CompilerBackend
@testable import CompilerCore
import Testing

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
