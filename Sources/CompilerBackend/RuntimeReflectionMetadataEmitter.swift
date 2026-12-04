import Foundation

/// Globals emitted:
/// - `<symbolPrefix>_?kk_reflection_metadata_size` (i64): total byte count of the serialized blob
/// - `<symbolPrefix>_?kk_reflection_metadata_words` (i64): number of i64 words
/// - `<symbolPrefix>_?kk_reflection_metadata` ([N x i8]): the serialized blob
///
/// Layout:
/// ```
/// [4 bytes] magic: "KKRM" (0x4D524B4B)
/// [4 bytes] version: 1 (little-endian u32)
/// [4 bytes] record_count (little-endian u32)
/// [4 bytes] string_table_offset (little-endian u32)
/// For each record:
///   [1 byte]  kind (SymbolKind ordinal)
///   [1 byte]  flags (bit 0=dataClass, bit 1=sealedClass, bit 2=valueClass,
///                     bit 3=suspend, bit 4=inline)
///   [2 bytes] arity (little-endian u16)
///   [4 bytes] fqName string table index (little-endian u32)
///   [4 bytes] simpleName string table index (little-endian u32)
///   [4 bytes] superFqName string table index (little-endian u32, 0xFFFFFFFF if none)
///   [4 bytes] fieldCount (little-endian u32, 0xFFFFFFFF if unknown)
///   [4 bytes] instanceSizeWords (little-endian u32, 0xFFFFFFFF if unknown)
/// String table:
///   [4 bytes] entry count (little-endian u32)
///   For each entry:
///     [4 bytes] length in bytes (little-endian u32)
///     [N bytes] UTF-8 string data (NOT null-terminated)
import CompilerCore

struct RuntimeReflectionMetadataEmitter {
    static let magic: UInt32 = 0x4D52_4B4B

    static let version: UInt32 = 1

    static let sentinel: UInt32 = 0xFFFF_FFFF

    static let recordSize = 24

    static func serialize(_ records: [MetadataRecord]) -> Data {
        requireLeanResult(serializeReflectionMetadataWithLean(records: records))
    }

    static func emitGlobals(
        records: [MetadataRecord],
        bindings: LLVMCAPIBindings,
        module: LLVMCAPIBindings.LLVMModuleRef,
        context: LLVMCAPIBindings.LLVMContextRef,
        int64Type: LLVMCAPIBindings.LLVMTypeRef,
        symbolPrefix: String? = nil
    ) {
        let data = serialize(records)
        let byteCount = data.count
        let wordCount = (byteCount + 7) / 8
        let namePrefix = metadataSymbolPrefix(symbolPrefix)

        if let sizeGlobal = bindings.addGlobal(
            module: module,
            type: int64Type,
            name: "\(namePrefix)kk_reflection_metadata_size"
        ) {
            bindings.setExternalLinkage(sizeGlobal)
            if let sizeValue = bindings.constInt(int64Type, value: UInt64(byteCount)) {
                bindings.setInitializer(sizeGlobal, value: sizeValue)
            }
        }

        if let countGlobal = bindings.addGlobal(
            module: module,
            type: int64Type,
            name: "\(namePrefix)kk_reflection_metadata_words"
        ) {
            bindings.setExternalLinkage(countGlobal)
            if let countValue = bindings.constInt(int64Type, value: UInt64(wordCount)) {
                bindings.setInitializer(countGlobal, value: countValue)
            }
        }

        // Emit the whole blob as a single [byteCount x i8] constant global.
        // LLVMConstStringInContext accepts an explicit length (embedded NULs
        // are fine) and DontNullTerminate keeps the array type an exact match.
        // Older libLLVM builds without the const-string/array bindings keep
        // the per-word encoding as a fallback.
        if let int8Type = bindings.int8Type(context: context),
           let arrayTypeFn = bindings.arrayTypeFn,
           let constStringInContextFn = bindings.constStringInContextFn,
           let blobType = arrayTypeFn(int8Type, UInt32(byteCount))
        {
            let blobValue = data.withUnsafeBytes { rawBuffer in
                rawBuffer.bindMemory(to: CChar.self).baseAddress.flatMap {
                    constStringInContextFn(context, $0, UInt32(byteCount), 1)
                }
            }
            if let blobValue,
               let blobGlobal = bindings.addGlobal(
                   module: module,
                   type: blobType,
                   name: "\(namePrefix)kk_reflection_metadata"
               )
            {
                bindings.setExternalLinkage(blobGlobal)
                bindings.setGlobalConstantFn?(blobGlobal, 1)
                bindings.setInitializer(blobGlobal, value: blobValue)
                return
            }
        }

        var words: [UInt64] = []
        words.reserveCapacity(wordCount)
        for wordIdx in 0 ..< wordCount {
            var word: UInt64 = 0
            for byteIdx in 0 ..< 8 {
                let offset = wordIdx * 8 + byteIdx
                if offset < byteCount {
                    word |= UInt64(data[offset]) << (byteIdx * 8)
                }
            }
            words.append(word)
        }

        for (i, word) in words.enumerated() {
            let name = "\(namePrefix)kk_reflection_metadata_w\(i)"
            if let wordGlobal = bindings.addGlobal(module: module, type: int64Type, name: name) {
                bindings.setExternalLinkage(wordGlobal)
                if let wordValue = bindings.constInt(int64Type, value: word) {
                    bindings.setInitializer(wordGlobal, value: wordValue)
                }
            }
        }
    }



    private static func metadataSymbolPrefix(_ moduleName: String?) -> String {
        guard let moduleName, !moduleName.isEmpty else { return "" }
        let normalized = moduleName.unicodeScalars.map { scalar in
            CharacterSet.alphanumerics.contains(scalar) ? String(scalar) : "_"
        }.joined()
        let stripped = normalized.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        guard !stripped.isEmpty else { return "" }
        return "\(stripped)__"
    }
}
