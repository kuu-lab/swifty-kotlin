import CompilerCore
import Testing

@Suite
struct JVMArrayAccessLeanTests {
    @Test
    func preservesPrimitiveUnsignedReferenceAndNestedElements() {
        #expect(LeanJVMArrayAccess.element(of: .reference("[Z", nullable: false)) == .element(.boolean))
        #expect(LeanJVMArrayAccess.element(of: .unsignedArray(.ulong, nullable: true)) == .element(.ulong))
        #expect(LeanJVMArrayAccess.element(of: .reference("[[I", nullable: false)) == .element(.reference("[I", nullable: true)))
        #expect(LeanJVMArrayAccess.element(of: .reference("[L漢字;", nullable: false)) == .element(.reference("漢字", nullable: true)))
        #expect(LeanJVMArrayAccess.element(of: .reference("[Ljava/lang/String", nullable: false)) == .unsupported)
        #expect(LeanJVMArrayAccess.element(of: .string) == .notArray)
    }

    @Test
    func emitsLoadAndStoreOpcodesForAllCarriers() {
        let families: [(JVMValueType, UInt8, UInt8)] = [
            (.int, 0x2e, 0x4f), (.uint, 0x2e, 0x4f), (.ulong, 0x2f, 0x50),
            (.float, 0x30, 0x51), (.double, 0x31, 0x52), (.string, 0x32, 0x53),
            (.boolean, 0x33, 0x54), (.ubyte, 0x33, 0x54), (.char, 0x34, 0x55), (.ushort, 0x35, 0x56),
        ]
        for (type, load, store) in families {
            #expect(LeanJVMArrayAccess.opcode(for: type, store: false) == load)
            #expect(LeanJVMArrayAccess.opcode(for: type, store: true) == store)
        }
    }
}
