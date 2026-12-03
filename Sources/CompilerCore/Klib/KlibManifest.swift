import Foundation

/// Kotlin writes `manifest` with `java.util.Properties.store`: one
/// `key=value` (or `key: value`) per line, `#`/`!` comment lines, `\`
/// line continuations, and `\t \n \r \f \\ \uXXXX` escapes. Duplicate keys
/// keep the last value, matching `Properties.load` semantics.
package enum JavaProperties {
    package static func parse(_ text: String) throws -> [(key: String, value: String)] {
        try LeanParser.javaProperties(text)
    }
}

/// Reference fields written by the Kotlin compiler include `unique_name`,
/// `compiler_version`, `abi_version`, `metadata_version`, `depends`,
/// `builtins_platform`, `ir_signature_versions`, `library_version` and the
/// platform target keys (`native_targets`, `wasm_targets`, `jsOutputName`).
package struct KlibManifest {
    package struct Version: Comparable, CustomStringConvertible {
        package let major: Int
        package let minor: Int
        package let patch: Int

        package init?(_ string: String, allowsSuffix: Bool = false) {
            let parts = string.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            guard (2 ... 3).contains(parts.count),
                  Self.isDecimal(parts[0]), Self.isDecimal(parts[1]),
                  let major = Int(parts[0]),
                  let minor = Int(parts[1])
            else { return nil }
            let patchField = parts.count > 2 ? parts[2] : "0"
            let digits = patchField.prefix(while: { $0.isASCII && $0.isNumber })
            let suffix = patchField.dropFirst(digits.count)
            guard !digits.isEmpty, let patch = Int(digits),
                  suffix.isEmpty || (allowsSuffix && (suffix.first == "-" || suffix.first == "+")) else {
                return nil
            }
            self.major = major
            self.minor = minor
            self.patch = patch
        }

        private static func isDecimal(_ string: String) -> Bool {
            !string.isEmpty && string.allSatisfy { $0.isASCII && $0.isNumber }
        }

        package static func < (lhs: Version, rhs: Version) -> Bool {
            (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
        }

        package var description: String { "\(major).\(minor).\(patch)" }
    }

    package enum Compatibility: Equatable {
        case supported
        case unsupported(reason: String)
    }

    package let uniqueName: String
    package let compilerVersion: Version?
    package let abiVersion: Version?
    package let metadataVersion: Version?
    package let libraryVersion: String?
    package let irSignatureVersions: Set<Int>
    package let depends: [String]
    package let builtinsPlatform: String?
    package let properties: [String: String]

    package init(contents: String) throws {
        var props: [String: String] = [:]
        for (key, value) in try JavaProperties.parse(contents) {
            props[key] = value
        }
        self.properties = props
        guard let uniqueName = props["unique_name"], !uniqueName.isEmpty else {
            throw KlibFormatError.missingManifestKey("unique_name")
        }
        self.uniqueName = uniqueName
        self.compilerVersion = props["compiler_version"].flatMap { Version($0, allowsSuffix: true) }
        self.abiVersion = props["abi_version"].flatMap { Version($0) }
        self.metadataVersion = props["metadata_version"].flatMap { Version($0) }
        self.libraryVersion = props["library_version"]
        self.builtinsPlatform = props["builtins_platform"]
        self.irSignatureVersions = Set(
            (props["ir_signature_versions"] ?? "1")
                .split(whereSeparator: { $0 == "," || $0 == " " })
                .compactMap { Int($0) }
        )
        self.depends = (props["depends"] ?? "")
            .split(whereSeparator: { $0 == " " || $0 == "," })
            .map(String.init)
    }

    /// Kotlin 2.4.21 writes ABI 2.4.0. Compiler release versions and the IR
    /// ABI are independent: accepting an unimplemented future ABI would
    /// silently misread its declarations. The reader also retains ABI 2.3.
    package var compatibility: Compatibility {
        guard let abiVersion else {
            return .unsupported(reason: properties["abi_version"] == nil
                ? "manifest is missing 'abi_version'"
                : "manifest has invalid 'abi_version': \(properties["abi_version"] ?? "")")
        }
        guard abiVersion >= Version("2.3.0")!, abiVersion <= Version("2.4.0")! else {
            return .unsupported(
                reason: "klib '\(uniqueName)' has unsupported abi_version \(abiVersion) (supported: 2.3.0 through 2.4.0)"
            )
        }
        let signatureTokens = (properties["ir_signature_versions"] ?? "1")
            .split(whereSeparator: { $0 == "," || $0 == " " })
        guard !signatureTokens.isEmpty,
              signatureTokens.allSatisfy({ token in
                  !token.isEmpty && token.allSatisfy { $0.isASCII && $0.isNumber } && Int(token) != nil
              }), !irSignatureVersions.isDisjoint(with: [1, 2]) else {
            return .unsupported(
                reason: "klib '\(uniqueName)' has no supported IR signature version (supported: 1,2; ir_signature_versions=\(properties["ir_signature_versions"] ?? ""))"
            )
        }
        return .supported
    }
}
