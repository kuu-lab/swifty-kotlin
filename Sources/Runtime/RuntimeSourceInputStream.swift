import Foundation
import RuntimeABI

/// Ordinary generated Kotlin subclasses carry per-object vtable registrations,
/// not a Swift stream storage box. A direct bridge call implements the base
/// method (including explicit super calls); a virtual consumer calls its slot.
struct RuntimeSourceInputStream {
    private let raw: Int
    private let readEntry: Int
    private let rangeEntry: Int

    init?(raw: Int) {
        let inputType = runtimeStableNominalTypeID(fqName: "java.io.InputStream")
        guard let object = resolveRuntimeHandle(raw, as: RuntimeObjectBox.self),
              object.classID != inputType,
              runtimeIsAssignable(sourceTypeID: object.classID, targetTypeID: inputType),
              let entries = runtimeStorage.withMetadataLock({ $0.objectVtableMethods[UInt(bitPattern: raw)] }),
              let read = entries[RuntimeInputStreamVTableSlot.read.rawValue], read != 0,
              let range = entries[RuntimeInputStreamVTableSlot.readRange.rawValue], range != 0
        else { return nil }
        self.raw = raw
        readEntry = read
        rangeEntry = range
    }

    func readRangeVirtually(_ bytes: Int, offset: Int, count: Int, outThrown: UnsafeMutablePointer<Int>?) -> Int {
        let call = unsafeBitCast(rangeEntry, to: (@convention(c) (Int, Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        return call(raw, bytes, offset, count, outThrown)
    }

    func readDefaultRange(_ bytes: Int, offset: Int, count: Int) throws -> Int {
        guard let array = runtimeArrayBox(from: bytes), !(array is RuntimeObjectBox) else {
            throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: "expected ByteArray"))
        }
        guard offset >= 0, count >= 0, offset <= array.count - count else {
            throw RuntimeThrownHandle(runtimeAllocateIndexOutOfBoundsException(message: "offset/count out of bounds"))
        }
        let read = unsafeBitCast(readEntry, to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self)
        var copied = 0
        while copied < count {
            var failure = 0
            let byte = read(raw, &failure)
            if failure != 0 {
                // Java InputStream's default range method returns a successful
                // prefix only for a later IOException, not for unchecked errors.
                if copied > 0 && runtimeInputReadIsIOException(failure) { break }
                throw RuntimeThrownHandle(failure)
            }
            if byte == -1 { return copied == 0 ? -1 : copied }
            array[offset + copied] = Int(Int8(truncatingIfNeeded: byte))
            copied += 1
        }
        return copied
    }
}

private func runtimeInputReadIsIOException(_ raw: Int) -> Bool {
    let type = runtimeStableNominalTypeID(fqName: "java.io.IOException")
    if let throwable = runtimeThrowableBox(from: raw) {
        return runtimeThrowableMatchesNominalTypeID(throwable, targetTypeID: type)
    }
    guard let object = resolveRuntimeHandle(raw, as: RuntimeObjectBox.self) else { return false }
    return runtimeIsAssignable(sourceTypeID: object.classID, targetTypeID: type)
}
