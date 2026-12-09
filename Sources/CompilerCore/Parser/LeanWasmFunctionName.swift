import Foundation

package enum LeanWasmFunctionName {
    private typealias WasmFunctionNameQuery = @convention(c) (
        UnsafeRawPointer, UInt8, UInt64
    ) -> UInt64
    private typealias WasmFunctionNameEnd = @convention(c) (
        UnsafeRawPointer, WasmFunctionNameQuery, UInt64
    ) -> UInt64

    private enum WasmFunctionNameQueryKind: UInt8 {
        case namespaceSeparator = 0
        case syntheticIDSuffix = 1
        case numberSuffix = 2
        case syntheticPrefix = 3
    }

    private static let wasmFunctionNameEndEntry = LeanParser.featureSymbol(
        "kswiftk_lean_parser_wasm_function_name", as: WasmFunctionNameEnd.self
    )

    package static func demangle(_ name: String) -> String? {
        let prefix = "kk_fn_"
        guard name.hasPrefix(prefix) else { return nil }
        guard let compute = wasmFunctionNameEndEntry else {
            preconditionFailure("Lean Wasm function name demangler is unavailable")
        }
        let inner = String(name.dropFirst(prefix.count))
        let end = UInt64(inner.utf8.count)
        let result = withUnsafePointer(to: inner) { compute($0, queryWasmFunctionName, end) }
        precondition(result <= end, "Lean returned an invalid Wasm function name boundary")
        return wasmFunctionNamePrefix(inner, endOffset: result)
    }

    private static let queryWasmFunctionName: WasmFunctionNameQuery = { pointer, tag, endOffset in
        let inner = pointer.assumingMemoryBound(to: String.self).pointee
        let name = wasmFunctionNamePrefix(inner, endOffset: endOffset)
        guard let kind = WasmFunctionNameQueryKind(rawValue: tag) else {
            preconditionFailure("Lean requested an unknown Wasm function name query")
        }
        let separator: String
        switch kind {
        case .namespaceSeparator: separator = "__"
        case .syntheticIDSuffix: separator = "_s"
        case .numberSuffix: separator = "_"
        case .syntheticPrefix: return name.hasPrefix("__") ? 0 : .max
        }
        // Foundation matching and Swift numeric graphemes define the suffix boundaries.
        guard let range = name.range(of: separator, options: .backwards) else { return .max }
        if kind != .namespaceSeparator {
            let suffix = name[range.upperBound...]
            guard !suffix.isEmpty, suffix.allSatisfy(\.isNumber) else { return .max }
        }
        return UInt64(name[..<range.lowerBound].utf8.count)
    }

    private static func wasmFunctionNamePrefix(_ name: String, endOffset: UInt64) -> String {
        if endOffset == name.utf8.count { return name }
        return String(decoding: name.utf8.prefix(Int(endOffset)), as: UTF8.self)
    }
}
