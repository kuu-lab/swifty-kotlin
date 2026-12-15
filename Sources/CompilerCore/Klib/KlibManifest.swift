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
            guard let version = LeanParser.klibManifestVersion(string, allowsSuffix: allowsSuffix) else {
                return nil
            }
            self.major = version.major
            self.minor = version.minor
            self.patch = version.patch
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
        let fields = Self.listFields(signatures: props["ir_signature_versions"], depends: props["depends"])
        self.irSignatureVersions = fields.versions
        self.depends = fields.dependencies
    }

    private static func listFields(signatures: String?, depends: String?) -> (versions: Set<Int>, dependencies: [String]) {
        // Preserve Swift Character boundaries, including separators with combining marks.
        func unit(_ character: Character) -> UInt64 {
            character.asciiValue.map(UInt64.init) ?? 256
        }
        let dependencies = Array(depends ?? "")
        var characters = (signatures ?? "").map(unit)
        let signatureLength = characters.count
        characters.append(contentsOf: dependencies.lazy.map(unit))
        let input = KlibManifestFieldsInput(
            characters: characters,
            signatureLength: UInt64(signatureLength),
            hasSignatures: signatures != nil
        )
        let result = requireLeanResult(LeanParser.runScan(input))
        guard let count = Int(exactly: result.signatureCount),
              count <= result.values.count,
              (result.values.count - count).isMultiple(of: 2) else {
            preconditionFailure("Invalid Lean manifest field layout")
        }
        let versions = Set(result.values.prefix(count).map { Int(Int64(bitPattern: $0)) })
        var names: [String] = []
        for i in stride(from: count, to: result.values.count, by: 2) {
            guard let start = Int(exactly: result.values[i]),
                  let end = Int(exactly: result.values[i + 1]),
                  start < end, end <= dependencies.count else {
                preconditionFailure("Invalid Lean manifest dependency span")
            }
            names.append(String(dependencies[start ..< end]))
        }
        return (versions, names)
    }

    /// Kotlin 2.4.21 writes ABI 2.4.0. Compiler release versions and the IR
    /// ABI are independent: accepting an unimplemented future ABI would
    /// silently misread its declarations. The reader also retains ABI 2.3.
    package var compatibility: Compatibility {
        switch LeanParser.klibCompatibility(
            abiVersion: properties["abi_version"],
            irSignatureVersions: properties["ir_signature_versions"]
        ) {
        case .supported:
            return .supported
        case .missingAbi:
            return .unsupported(reason: "manifest is missing 'abi_version'")
        case .invalidAbi:
            return .unsupported(reason: "manifest has invalid 'abi_version': \(properties["abi_version"] ?? "")")
        case .unsupportedAbi:
            return .unsupported(
                reason: "klib '\(uniqueName)' has unsupported abi_version \(abiVersion?.description ?? (properties["abi_version"] ?? "")) (supported: 2.3.0 through 2.4.0)"
            )
        case .unsupportedSignatures:
            return .unsupported(
                reason: "klib '\(uniqueName)' has no supported IR signature version (supported: 1,2; ir_signature_versions=\(properties["ir_signature_versions"] ?? ""))"
            )
        }
    }
}
