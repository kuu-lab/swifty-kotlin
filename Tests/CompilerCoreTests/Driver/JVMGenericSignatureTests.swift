@testable import CompilerCore
import Testing

@Suite
struct JVMClassSignatureLeanTests {
    @Test
    func classfileSignaturePreservesParameterNamesErasureAndSupertypeKeys() throws {
        let parent = "Lfixture/親<Lfixture/箱<T𐐀;>;>.Nested<+[I-[[TT;*>;"
        let interface = "Lfixture/Face<TT;>;"
        let signature = "<𐐀:Ljava/lang/Object;:Ljava/lang/Runnable;:Ljava/io/Serializable;"
            + "T::Ljava/lang/Comparable<TT;>;>\(parent)\(interface)Lfixture/Raw;"
        var reader = JVMClassReader(bytes: try classFile(signature: signature))
        let info = try reader.read()

        #expect(info.genericSignature == signature)
        #expect(info.classTypeParameterNames == ["𐐀", "T"])
        #expect(info.javaClassTypeParameterBounds == [
            "𐐀": ["Ljava/lang/Object;", "Ljava/lang/Runnable;", "Ljava/io/Serializable;"],
            "T": ["Ljava/lang/Comparable<TT;>;"],
        ])
        #expect(info.genericSupertypeSignatures == ["fixture/親": parent, "fixture/Face": interface])
    }

    @Test
    func preservesBoundAndSupertypeOrderSemantics() throws {
        let result = try JVMClassReader.classSignature(
            "<A:Lpkg/Base;:Ljava/lang/Object;B:TC;>Lpkg/Super<TA;>;Lpkg/Outer.Inner<TB;>;Lpkg/Super<TB;>;"
        )
        #expect(result.parameters == ["A", "B"])
        #expect(result.bounds == ["A": ["Lpkg/Base;"], "B": ["TC;"]])
        #expect(result.supertypes == [
            "pkg/Outer.Inner": "Lpkg/Outer.Inner<TB;>;",
            "pkg/Super": "Lpkg/Super<TB;>;",
        ])
    }

    @Test
    func absentSignatureAndOmittedBounds() throws {
        let absent = try JVMClassReader.classSignature(nil)
        #expect(absent.parameters.isEmpty && absent.bounds.isEmpty && absent.supertypes.isEmpty)
        let unbounded = try JVMClassReader.classSignature("<A:T:Long:>Ljava/lang/Object;")
        #expect(unbounded.parameters == ["A", "T", "Long"])
        #expect(unbounded.bounds.isEmpty && unbounded.supertypes.isEmpty)
    }

    @Test(arguments: [
        "", "<T:Ljava/lang/Object;>", "<T:", "<:LA;>LB;", "<>LA;", "<T::>LA;",
        "<T:TU>LA;", "<T:LA<>;>LB;", "Lpkg/Super", "Lpkg/Super<TT;",
        "Lpkg/Super<TT;>", "Lpkg/Super<+I>;", "Lpkg/Super<-*>;",
        "Lpkg/Super<[V>;", "Lpkg/Super<T;>;", "Lpkg/Super<+[>;",
        "Lpkg/Super;TT;", "Lpkg/Super;Lpkg//Interface;", "Lpkg/Super;trailing",
    ])
    func rejectsMalformedClassfiles(signature: String) throws {
        var reader = JVMClassReader(bytes: try classFile(signature: signature))
        #expect(throws: JVMClassReader.Invalid.self) { try reader.read() }
    }

    @Test
    func depthLimitAlsoAppliesToPrimitiveArrays() throws {
        func signature(_ dimensions: Int) -> String {
            "Lpkg/Super<+" + String(repeating: "[", count: dimensions) + "I>;"
        }
        #expect(try JVMClassReader.classSignature(signature(62)).supertypes.count == 1)
        #expect(throws: JVMClassReader.Invalid.self) {
            try JVMClassReader.classSignature(signature(63))
        }
    }

    @Test
    func manyShortSupertypesFitTheGeneratedScanBuffer() throws {
        let generic = "Lpkg/Generic<*>;"
        let result = try JVMClassReader.classSignature(String(repeating: "Lx;", count: 256) + generic)
        #expect(result.supertypes == ["pkg/Generic": generic])
    }

    private func classFile(signature: String) throws -> [UInt8] {
        func utf8(_ value: String) throws -> [UInt8] {
            let bytes = try JVMModifiedUTF8.encode(Array(value.utf16))
            return [1, UInt8(bytes.count >> 8), UInt8(truncatingIfNeeded: bytes.count)] + bytes
        }

        var bytes: [UInt8] = [0xCA, 0xFE, 0xBA, 0xBE, 0, 0, 0, 52, 0, 7]
        bytes += try utf8("fixture/Provider")
        bytes += [7, 0, 1]
        bytes += try utf8("java/lang/Object")
        bytes += [7, 0, 3]
        bytes += try utf8("Signature")
        bytes += try utf8(signature)
        bytes += [0, 0x21, 0, 2, 0, 4, 0, 0, 0, 0, 0, 0, 0, 1]
        bytes += [0, 5, 0, 0, 0, 2, 0, 6]
        return bytes
    }
}

@Suite struct JVMValueGenericSignatureTests {
    private let wrapper = JVMValueType.reference("Box", nullable: false)
    private let list = JVMValueType.reference("java/util/List", nullable: false)
    private let object = JVMValueType.reference("java/lang/Object", nullable: false)

    @Test func reconstructsFormalsReceiverInputAndOutput() throws {
        let source = method(
            "<A:Ljava/lang/Object;>(LBox<+Ljava/lang/String;>;LBox<-[TA;>;TA;)LBox<*>;",
            parameters: [wrapper, wrapper, object],
            result: wrapper
        )
        let physical = JVMFunctionReference(name: "test", parameters: [list, list, list, object], result: list, owner: "Box")
        let values = ["Box": ("Ljava/util/List<TT;>;", "Ljava/util/List<+TT;>;", ["T"])]
        #expect(try adaptedValueSignature(source, reference: physical, receiverOffset: 1, values: values) ==
            "<A:Ljava/lang/Object;>(Ljava/util/List<+TT;>;Ljava/util/List<Ljava/lang/String;>;Ljava/util/List<+[TA;>;TA;)Ljava/util/List<Ljava/lang/Object;>;")
    }

    @Test func substitutesNestedOwnerArgumentsAndRetriesExpandedOutput() throws {
        let nested = "L例/外<Ljava/lang/String;>.内<Ljava/util/List<T型;>;>;"
        let template = String(repeating: "TT;", count: 12)
        let source = method("(LBox<\(nested)>;)V", parameters: [wrapper])
        let physical = JVMFunctionReference(name: "test", parameters: [list], result: .unit)
        let values = ["Box": ("Ljava/util/List<TT;>;", "L例/外<\(template)>.内<TT;>;", ["T"])]
        #expect(try adaptedValueSignature(source, reference: physical, receiverOffset: 0, values: values) ==
            "(L例/外<\(String(repeating: nested, count: 12))>.内<\(nested)>;)V")
    }

    @Test func retainsUnchangedTypesAndUsesErasedDescriptorsForArrayAndVariableCarriers() throws {
        let other = JVMValueType.reference("Other", nullable: false)
        let source = method("(LBox<*>;LOther<TT;>;LBox<*>;)LOther<TT;>;", parameters: [wrapper, other, wrapper], result: other)
        let array = JVMValueType.reference("[Ljava/lang/Object;", nullable: false)
        let physical = JVMFunctionReference(name: "test", parameters: [.int, .long, array, object, wrapper], result: object)
        let values = ["Box": ("[TT;", "[TT;", ["T"]), "Other": ("TT;", "TT;", ["T"])]
        #expect(try adaptedValueSignature(source, reference: physical, receiverOffset: 2, values: values) ==
            "(IJ[Ljava/lang/Object;Ljava/lang/Object;LBox<*>;)Ljava/lang/Object;")
        #expect(try adaptedValueSignature(source, reference: physical, receiverOffset: 1, values: values) == nil)
    }

    private func method(_ signature: String, parameters: [JVMValueType], result: JVMValueType = .unit) -> JVMFunction {
        JVMFunction(
            reference: JVMFunctionReference(name: "test", parameters: parameters, result: result),
            isPrivate: false,
            locals: [],
            parameterCount: parameters.count,
            instructions: [],
            parameterNames: [],
            isInternal: false,
            genericSignature: signature
        )
    }
}
