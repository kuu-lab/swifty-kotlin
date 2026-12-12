@testable import CompilerCore
import Testing

@Suite
struct JVMUnsignedConversionPolicyTests {
    @Test func copyMatchesLegacyGuardAcrossJVMRepresentations() {
        let types: [(type: JVMValueType, nullableUnsignedArray: Bool)] = [
            (.unit, false),
            (.int, false),
            (.uint, false),
            (.string, false),
            (.reference("java/lang/Object", nullable: false), false),
            (.reference("java/lang/Object", nullable: true), false),
            (.reference("java/lang/Object", nullable: true, platform: true), false),
            (.reference("[I", nullable: true), false),
            (.reference("kotlin/UIntArray", nullable: true), false),
            (.unsignedArray(.uint, nullable: false), false),
            (.unsignedArray(.uint, nullable: true), true),
            (.unsignedArray(.ubyte, nullable: true), true),
            (.unsignedArray(.ushort, nullable: true), true),
            (.unsignedArray(.ulong, nullable: true), true),
        ]
        for source in types {
            for target in types {
                let expected = source.type != target.type && target.type.isNullable &&
                    source.type.referenceName != nil && target.type.referenceName != nil &&
                    (source.nullableUnsignedArray || target.nullableUnsignedArray)
                #expect(LeanJVMUnsignedConversionPolicy.needsNullCheck(from: source.type, to: target.type) == expected)
            }
        }
    }

    @Test func callKeepsItsDestinationOrUsesTheRequiredCarrier() {
        let nullableArray = JVMValueType.unsignedArray(.uint, nullable: true)
        let nullableObject = JVMValueType.reference("java/lang/Object", nullable: true)
        let operandTypes: [JVMValueType] = [nullableArray, .unsignedArray(.uint, nullable: false), nullableObject]
        let declaredTypes: [JVMValueType] = [nullableArray, nullableObject, .unsignedArray(.ubyte, nullable: true)]
        for valueType in operandTypes {
            for declared in declaredTypes {
                for isSuspend in [false, true] {
                    for inlineContinuation in [false, true] {
                        let expected: JVMValueType?
                        if valueType != nullableArray {
                            expected = nil
                        } else if isSuspend && inlineContinuation {
                            expected = nullableObject
                        } else {
                            expected = valueType == declared ? nil : declared
                        }
                        let actual = LeanJVMUnsignedConversionPolicy.temporaryType(
                            for: .call(declaredResult: declared, isSuspend: isSuspend),
                            valueType: valueType, hasInlineContinuation: inlineContinuation
                        )
                        #expect(actual == expected)
                    }
                }
            }
        }
    }

    @Test func arrayAndObjectBoundariesUseTheRequiredCarrier() {
        let nullableArray = JVMValueType.unsignedArray(.ulong, nullable: true)
        let boxedArray = JVMValueType.reference("kotlin/ULongArray", nullable: true)
        let nullableObject = JVMValueType.reference("java/lang/Object", nullable: true)
        let cases: [(LeanJVMUnsignedConversionPolicy.Use, Bool, JVMValueType?)] = [
            (.arrayLoad, false, boxedArray),
            (.arrayStore(arrayType: .reference("[Ljava/lang/Object;", nullable: false)), false, boxedArray),
            (.arrayStore(arrayType: .unsignedArray(.ulong, nullable: false)), false, nil),
            (.arrayStore(arrayType: boxedArray), false, nil),
            (.print, false, nullableObject),
            (.returnValue, false, nil),
            (.returnValue, true, nullableObject),
        ]
        for (use, inlineContinuation, expected) in cases {
            #expect(LeanJVMUnsignedConversionPolicy.temporaryType(
                for: use, valueType: nullableArray, hasInlineContinuation: inlineContinuation
            ) == expected)
            #expect(LeanJVMUnsignedConversionPolicy.temporaryType(
                for: use, valueType: boxedArray, hasInlineContinuation: inlineContinuation
            ) == nil)
        }
    }
}
