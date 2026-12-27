#if canImport(Testing)
import Testing
@testable import CompilerCore

extension AndroidXContextServiceTests {
    @Test
    func sharedScanEncodingKeepsExactWireBytes() {
        func word(_ value: UInt64) -> [UInt8] {
            var littleEndian = value.littleEndian
            return withUnsafeBytes(of: &littleEndian) { Array($0) }
        }
        func string(_ value: String) -> [UInt8] {
            word(UInt64(value.utf8.count)) + Array(value.utf8)
        }

        var bytes: [UInt8] = []
        JVMClasspathScanEncoding.appendU64(&bytes, 0x0102_0304_0506_0708)
        JVMClasspathScanEncoding.appendString(&bytes, "é🧪")
        #expect(bytes == [8, 7, 6, 5, 4, 3, 2, 1] + string("é🧪"))

        let owner = "actual/Owner"
        let methods = (0 ..< 8).map { flags in
            JVMForeignMethod(
                owner: owner, name: "mé\(flags)", descriptor: "()V",
                parameters: [], result: .unit, isStatic: flags & 1 != 0,
                isInterface: false, isAbstract: false,
                isProtected: flags & 2 != 0, isPackagePrivate: flags & 4 != 0
            )
        }
        var missing: [UInt8] = []
        JVMClasspathScanEncoding.appendClassInput(&missing, expectedOwner: "missing/Owner", info: nil)
        #expect(missing == word(0) + word(0) + string("missing/Owner") + word(0))
        for (facade, status) in [(nil as Bool?, UInt64(1)), (false, 2), (true, 3)] {
            let info = JVMClassInfo(
                name: owner, flags: 0, superclass: nil, interfaces: [],
                methods: methods, genericSignature: nil, isKotlinFileFacade: facade
            )
            var actual: [UInt8] = []
            JVMClasspathScanEncoding.appendClassInput(&actual, expectedOwner: "ignored/Owner", info: info)
            var expected = word(1) + word(status) + string(owner) + word(8)
            for flags in 0 ..< 8 {
                expected += string("mé\(flags)") + string("()V") + word(UInt64(flags))
            }
            #expect(actual == expected)
        }
        #expect(JVMClasspathScanEncoding.decodeIndex(0) == nil)
        #expect(JVMClasspathScanEncoding.decodeIndex(1) == 0)
        #expect(JVMClasspathScanEncoding.decodeIndex(8) == 7)
        #expect(JVMClasspathScanEncoding.decodeIndex(UInt64(Int.max)) == Int.max - 1)
        #expect(JVMClasspathScanEncoding.decodeIndex(UInt64(Int.max) + 1) == nil)
        #expect(JVMClasspathScanEncoding.decodeIndex(UInt64.max) == nil)
    }
}
#endif
