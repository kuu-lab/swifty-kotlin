@testable import CompilerBackend
import RuntimeABI
import Testing

@Suite
struct FlatRuntimeCallShapeTests {
    @Test
    func flatRoutesPreserveArgumentOrderAliasesAndRealThrownChannels() throws {
        let strings = NativeEmitter.flatStringReturnCallSpecs
        let scalars = NativeEmitter.flatScalarReturnCallSpecs
        let concat = try #require(strings["__kk_string_concat_flat"])
        #expect(concat.stringArgumentPositions == [0, 1])
        #expect(concat.extraArgumentCount == 0)
        #expect(!concat.canThrow)

        let format = try #require(strings["__kk_string_format_locale_flat"])
        #expect(format.stringArgumentPositions == [1])
        #expect(format.extraArgumentCount == 2)
        #expect(format.canThrow)

        // The registry's effect flag is not sufficient to append an ABI slot.
        let lowercase = try #require(strings["kk_string_lowercase_flat"])
        #expect(RuntimeABISpec.byName[lowercase.flatName]?.isThrowing == true)
        #expect(!lowercase.canThrow)

        let legacy = try #require(scalars["__kk_string_builder_append_obj"])
        let flat = try #require(scalars[legacy.flatName])
        #expect(legacy.flatName == "__kk_string_builder_append_obj_flat")
        #expect(legacy.stringArgumentPositions == [1])
        #expect(legacy.extraArgumentCount == 1)
        #expect(legacy.stringArgumentPositions == flat.stringArgumentPositions)
        #expect(legacy.extraArgumentCount == flat.extraArgumentCount)
        #expect(legacy.canThrow == flat.canThrow)

        let scalar = try #require(scalars["__kk_string_toInt_radix_flat"])
        #expect(scalar.stringArgumentPositions == [0])
        #expect(scalar.extraArgumentCount == 1)
        #expect(scalar.canThrow)
    }

    @Test
    func unsupportedABIStructuresAreRejectedRatherThanFlattenedAsScalars() {
        func abi(_ parameters: [RuntimeABIParameter], returnType: RuntimeABICType = .intptr,
                 isThrowing: Bool = false) -> RuntimeABIFunctionSpec {
            RuntimeABIFunctionSpec(
                name: "test", parameters: parameters, returnType: returnType,
                section: "test", isThrowing: isThrowing
            )
        }
        let data = RuntimeABIParameter(name: "receiverData", type: .nullableConstUInt8Pointer)
        let length = RuntimeABIParameter(name: "receiverLength", type: .intptr)
        let bytes = RuntimeABIParameter(name: "receiverByteCount", type: .intptr)
        let hash = RuntimeABIParameter(name: "receiverHash", type: .intptr)
        let thrown = RuntimeABIParameter(name: "outThrown", type: .nullableIntptrPointer)
        let group = [data, length, bytes, hash]
        #expect(NativeEmitter.FlatRuntimeCallShape(abi: abi(group), returnsString: false) != nil)
        #expect(NativeEmitter.FlatRuntimeCallShape(abi: abi([data, bytes, length, hash]), returnsString: false) == nil)
        #expect(NativeEmitter.FlatRuntimeCallShape(abi: abi([data, length, bytes]), returnsString: false) == nil)
        #expect(NativeEmitter.FlatRuntimeCallShape(abi: abi(group + [thrown]), returnsString: false) == nil)
        #expect(NativeEmitter.FlatRuntimeCallShape(
            abi: abi(group, returnType: .nullableUInt8Pointer), returnsString: true
        ) == nil)
    }
}
