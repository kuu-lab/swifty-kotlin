@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite struct JVMAnnotationPrimitiveLeanMigrationTests {
    @Test func narrowsIntOnlyWithinInclusiveBounds() throws {
        let builder = try JVMProgramBuilder(context: semaContext(from: "", includeStdlib: false))
        let ranges: [(type: JVMValueType, tag: UInt8, lower: Int32, upper: Int32)] = [
            (.byte, UInt8(ascii: "B"), -128, 127),
            (.short, UInt8(ascii: "S"), -32_768, 32_767),
            (.char, UInt8(ascii: "C"), 0, 65_535),
        ]
        for (type, tag, lower, upper) in ranges {
            for number in [lower, upper] {
                let result = try builder.checkedAnnotationValue(.constant(.int(number)), type: type)
                guard case let .integral(actual, actualTag) = result else {
                    Issue.record("Expected a tagged integral value for \(type).")
                    continue
                }
                #expect(actual == number)
                #expect(actualTag == tag)
            }
            for number in [lower - 1, upper + 1, Int32.min, Int32.max] {
                try expectMismatch(.constant(.int(number)), type: type, builder: builder)
            }
        }
    }

    @Test func widensBothIntExtremesAndChecksPrimitiveKinds() throws {
        let builder = try JVMProgramBuilder(context: semaContext(from: "", includeStdlib: false))
        for number in [Int32.min, Int32.max] {
            let result = try builder.checkedAnnotationValue(.constant(.int(number)), type: .long)
            guard case let .constant(.long(actual)) = result else {
                Issue.record("Expected a Long annotation value.")
                continue
            }
            #expect(actual == Int64(number))
        }

        let stringType = JVMValueType.reference("java/lang/String", nullable: true, platform: true)
        let stringValue = try builder.checkedAnnotationValue(.constant(.string("text")), type: stringType)
        guard case let .constant(.string(text)) = stringValue else {
            Issue.record("Expected a String annotation value.")
            return
        }
        #expect(text == "text")
        let rejected: [(JVMAnnotationValue, JVMValueType)] = [
            (.constant(.long(1)), .int),
            (.constant(.int(1)), .uint),
            (.constant(.float(1)), .double),
            (.constant(.double(1)), .float),
            (.constant(.boolean(true)), .int),
            (.constant(.null), stringType),
            (.constant(.string("text")), .reference("java/lang/Object", nullable: true)),
            (.integral(0, UInt8(ascii: "I")), .int),
        ]
        for (value, type) in rejected {
            try expectMismatch(value, type: type, builder: builder)
        }
    }

    @Test func preservesMatchingTagsAndChecksArrayElements() throws {
        let builder = try JVMProgramBuilder(context: semaContext(from: "", includeStdlib: false))
        let byte = UInt8(ascii: "B")
        let array = JVMValueType.reference("[B", nullable: false)
        let result = try builder.checkedAnnotationValue(
            .array([.integral(-128, byte), .constant(.int(127))]), type: array
        )
        guard case let .array(elements) = result, elements.count == 2,
              case let .integral(lower, lowerTag) = elements[0],
              case let .integral(upper, upperTag) = elements[1]
        else {
            Issue.record("Expected two tagged integral array elements.")
            return
        }
        #expect(lower == -128 && lowerTag == byte)
        #expect(upper == 127 && upperTag == byte)

        try expectMismatch(.array([.constant(.int(128))]), type: array, builder: builder, element: .byte)
        try expectMismatch(.integral(-128, byte), type: .short, builder: builder)
        try expectMismatch(.integral(-128, byte), type: .ubyte, builder: builder)
    }

    private func expectMismatch(
        _ value: JVMAnnotationValue, type: JVMValueType, builder: JVMProgramBuilder,
        element: JVMValueType? = nil
    ) throws {
        do {
            _ = try builder.checkedAnnotationValue(value, type: type)
            Issue.record("Expected an annotation argument mismatch for \(type).")
        } catch let error as JVMFrontendError {
            #expect(error.message == "JVM annotation argument does not match element type \((element ?? type).descriptor).")
        }
    }
}
