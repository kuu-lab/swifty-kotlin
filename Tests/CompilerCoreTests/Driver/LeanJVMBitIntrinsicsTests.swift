@testable import CompilerCore
import Testing

struct LeanJVMBitIntrinsicsTests {
    @Test
    func selectsJDKIntrinsics() throws {
        for (receiver, raw, canonical): (LeanParser.JVMBitIntrinsicReceiver, LeanParser.JVMBitIntrinsic, LeanParser.JVMBitIntrinsic) in [
            (.float, .floatToRawIntBits, .floatToIntBits),
            (.double, .doubleToRawLongBits, .doubleToLongBits),
        ] {
            #expect(try LeanParser.jvmBitIntrinsic(
                callee: ["kotlin", "toRawBits"], origin: .bundledStdlib, receiver: receiver,
                companion: [], argumentCount: 0, spread: false
            ) == raw)
            #expect(try LeanParser.jvmBitIntrinsic(
                callee: ["kotlin", "toBits"], origin: .residualStdlib, receiver: receiver,
                companion: [], argumentCount: 0, spread: false
            ) == canonical)
        }
        for (companion, intrinsic): (String, LeanParser.JVMBitIntrinsic) in [
            ("Float", .intBitsToFloat), ("Double", .longBitsToDouble),
        ] {
            #expect(try LeanParser.jvmBitIntrinsic(
                callee: ["kotlin", "fromBits"], origin: .synthetic, receiver: .other,
                companion: ["kotlin", companion, "Companion"], argumentCount: 1, spread: false
            ) == intrinsic)
        }
    }

    @Test(arguments: [LeanParser.JVMBitIntrinsicOrigin.user, .classpath])
    func rejectsNonStdlibOrigins(origin: LeanParser.JVMBitIntrinsicOrigin) throws {
        #expect(try LeanParser.jvmBitIntrinsic(
            callee: ["kotlin", "toBits"], origin: origin, receiver: .float,
            companion: [], argumentCount: 0, spread: false
        ) == nil)
        #expect(try LeanParser.jvmBitIntrinsic(
            callee: ["kotlin", "fromBits"], origin: origin, receiver: .other,
            companion: ["kotlin", "Float", "Companion"], argumentCount: 1, spread: false
        ) == nil)
    }

    @Test
    func rejectsIncorrectNamesAndArgumentShapes() throws {
        for name in [["ext", "toBits"], ["kotlin.toBits"]] {
            #expect(try LeanParser.jvmBitIntrinsic(
                callee: name, origin: .residualStdlib, receiver: .float,
                companion: [], argumentCount: 0, spread: false
            ) == nil)
        }
        for (companion, argumentCount, spread) in [
            (["kotlin", "Float", "Companion"], 1, true),
            (["kotlin", "Float", "Companion"], 2, false),
            (["kotlin", "Float.Companion"], 1, false),
            (["other", "Float", "Companion"], 1, false),
        ] {
            #expect(try LeanParser.jvmBitIntrinsic(
                callee: ["kotlin", "fromBits"], origin: .bundledStdlib, receiver: .other,
                companion: companion, argumentCount: argumentCount, spread: spread
            ) == nil)
        }
    }
}
