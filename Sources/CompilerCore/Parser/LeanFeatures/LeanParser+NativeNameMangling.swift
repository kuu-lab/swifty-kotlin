import Foundation

extension LeanParser {
    private static let nativeNameManglingEntry = featureSymbol(
        "kswiftk_lean_parser_native_name_mangling", as: WordPlan.self
    )

    /// Runs the Lean Native link-name mangler. Component character counts are
    /// part of the wire format because Swift `Character` boundaries are the
    /// source-format contract.
    static func nativeNameMangling(
        moduleName: String,
        fqComponents: [String],
        symbolKind: NativeNameManglingKindTag,
        declKind: NativeNameManglingDeclKindTag,
        signature: String
    ) -> String? {
        guard let entry = nativeNameManglingEntry else { return nil }

        func appendString(_ string: String, to input: inout [UInt64]) {
            let bytes = Array(string.utf8)
            input.append(UInt64(bytes.count))
            input.append(contentsOf: bytes.map(UInt64.init))
        }

        var input: [UInt64] = []
        appendString(moduleName, to: &input)
        input.append(UInt64(fqComponents.count))
        var encodedComponentByteCount = 0
        for component in fqComponents {
            let bytes = Array(component.utf8)
            let characterCount = component.count
            encodedComponentByteCount += String(characterCount).utf8.count + bytes.count
            input.append(UInt64(characterCount))
            input.append(UInt64(bytes.count))
            input.append(contentsOf: bytes.map(UInt64.init))
        }
        input.append(UInt64(symbolKind.rawValue))
        input.append(UInt64(declKind.rawValue))
        appendString(signature, to: &input)

        let componentSeparators = max(0, fqComponents.count - 1)
        let outputByteCount = 4 + moduleName.utf8.count + 2
            + encodedComponentByteCount + componentSeparators
            + 2 + symbolKind.codeByteCount + 2 + signature.utf8.count
            + 2 + 8
        let outputCapacity = outputByteCount + 1
        var output = Array(repeating: UInt64.max, count: max(1, outputCapacity))
        let wordCount = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard wordCount != UInt64.max, wordCount == UInt64(outputCapacity), wordCount >= 1 else { return nil }
        let byteCount = Int(output[0])
        guard byteCount == outputByteCount else { return nil }
        let bytes = output[1...].map { UInt8($0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}

package enum NativeNameManglingKindTag: UInt64 {
    case package = 0
    case `class` = 1
    case interface = 2
    case object = 3
    case enumClass = 4
    case annotationClass = 5
    case typeAlias = 6
    case function = 7
    case constructor = 8
    case property = 9
    case field = 10
    case backingField = 11
    case typeParameter = 12
    case valueParameter = 13
    case local = 14
    case label = 15

    package var codeByteCount: Int {
        self == .backingField ? 2 : 1
    }
}

package enum NativeNameManglingDeclKindTag: UInt64 {
    case automatic = 0
    case getter = 1
    case setter = 2
}

package func mangleNativeNameWithLean(
    moduleName: String,
    fqComponents: [String],
    symbolKind: NativeNameManglingKindTag,
    declKind: NativeNameManglingDeclKindTag,
    signature: String
) -> String? {
    LeanParser.nativeNameMangling(
        moduleName: moduleName,
        fqComponents: fqComponents,
        symbolKind: symbolKind,
        declKind: declKind,
        signature: signature
    )
}
