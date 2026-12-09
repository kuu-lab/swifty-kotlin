import Foundation

extension LeanParser {
    private static let nativeJvmNameEntry = featureSymbol(
        "kswiftk_lean_parser_native_jvm_name", as: WordPlan.self
    )
    private static let nativeCFunctionSymbolEntry = featureSymbol(
        "kswiftk_lean_parser_native_c_function_symbol", as: WordPlan.self
    )

    static func nativeJvmName(arguments: [String]) -> String? {
        let input = arguments.flatMap(utf8Segment)
        return runNativeSymbolEntry(nativeJvmNameEntry, input: input, capacity: input.count)
    }

    static func nativeCFunctionSymbol(
        id: Int32,
        declaredName: String,
        jvmName: String,
        facade: String,
        namespace: [String]
    ) -> String? {
        let input = [UInt64(UInt32(bitPattern: id))]
            + scalarSegment(declaredName) + scalarSegment(jvmName) + scalarSegment(facade)
            + namespace.flatMap(utf8Segment)
        // Allow two hex digits and at most one length digit per namespace byte,
        // plus the separator and length marker. The remaining overhead includes
        // the symbol ID and a possible leading underscore on each sanitized name.
        let namespaceCapacity = namespace.reduce(0) { $0 + 3 * ($1.utf8.count + 1) }
        let capacity = 24 + max(declaredName.utf8.count, jvmName.utf8.count)
            + facade.utf8.count + namespaceCapacity
        return runNativeSymbolEntry(nativeCFunctionSymbolEntry, input: input, capacity: capacity)
    }

    private static func utf8Segment(_ text: String) -> [UInt64] {
        [UInt64(text.utf8.count)] + text.utf8.map(UInt64.init)
    }

    private static func scalarSegment(_ text: String) -> [UInt64] {
        // The host Foundation CharacterSets define the existing Unicode ABI,
        // including the membership of combining marks.
        let scalars = text.unicodeScalars
        return [UInt64(scalars.count)] + scalars.map { scalar in
            let letter = CharacterSet.letters.contains(scalar) ? UInt64(1) << 32 : 0
            let alphanumeric = CharacterSet.alphanumerics.contains(scalar) ? UInt64(1) << 33 : 0
            return UInt64(scalar.value) | letter | alphanumeric
        }
    }

    private static func runNativeSymbolEntry(_ entry: WordPlan?, input: [UInt64], capacity: Int) -> String? {
        guard let entry else { return nil }
        var output = [UInt64](repeating: 0, count: capacity)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count <= UInt64(output.count) else { return nil }
        return String(bytes: output.prefix(Int(count)).map(UInt8.init), encoding: .utf8)
    }
}

package func selectNativeJvmNameWithLean(arguments: [String]) -> String? {
    guard !arguments.isEmpty else { return nil }
    let name = requireLeanResult(LeanParser.nativeJvmName(arguments: arguments))
    return name.isEmpty ? nil : name
}

package func renderNativeCFunctionSymbolWithLean(
    id: Int32,
    declaredName: String,
    jvmName: String?,
    facade: String?,
    namespace: [String]
) -> String {
    requireLeanResult(LeanParser.nativeCFunctionSymbol(
        id: id,
        declaredName: declaredName,
        jvmName: jvmName ?? "",
        facade: facade ?? "",
        namespace: namespace
    ))
}
