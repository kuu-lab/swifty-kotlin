import Foundation

enum IncrementalBuildConfiguration {
    private enum FieldValue {
        case json((any Encodable)?)
        case frontendFlags
        case stdlibManifestHash
        case target

        var isPresent: Bool {
            if case .json(let value) = self { return value != nil }
            return true
        }
    }

    private typealias Field = (key: String, value: FieldValue)

    private enum ManifestSource: UInt64 {
        case none, artifact, bundled
    }

    static func hash(for options: CompilerOptions, environmentFingerprint: [String]) -> String {
        let fields: [Field] = [
            ("schemaVersion", .json(IncrementalFrontendState.supportedVersion)),
            ("environmentFingerprint", .json(environmentFingerprint)),
            ("moduleName", .json(options.moduleName)),
            ("inputPaths", .json(options.inputs)),
            ("emit", .json(options.emit.rawValue)),
            ("searchPaths", .json(options.effectiveLibrarySearchPaths)),
            ("libraryPaths", .json(options.libraryPaths)),
            ("linkLibraries", .json(options.linkLibraries)),
            ("target", .target),
            ("optLevel", .json(options.optLevel.rawValue)),
            ("debugInfo", .json(options.debugInfo)),
            ("frontendFlags", .frontendFlags),
            ("irFlags", .json(options.irFlags)),
            ("runtimeFlags", .json(options.runtimeFlags)),
            ("stdlibOnly", .json(options.stdlibOnly)),
            ("stdlibLibraryPath", .json(options.stdlibLibraryPath)),
            ("stdlibManifestHash", .stdlibManifestHash),
            ("stdlibProfile", .json(options.stdlibProfile.rawValue)),
            ("entryPointFQName", .json(options.entryPointFQName)),
        ]
        let targetFields: [Field] = [
            ("arch", .json(options.target.arch)),
            ("vendor", .json(options.target.vendor)),
            ("os", .json(options.target.os)),
            ("osVersion", .json(options.target.osVersion)),
        ]

        var bytes: [UInt8] = []
        for field in fields + targetFields {
            bytes.append(field.value.isPresent ? 1 : 2)
            bytes.append(contentsOf: field.key.utf8)
            bytes.append(0)
        }
        for flag in options.frontendFlags {
            // Swift's prefix check uses grapheme boundaries. Zero terminates the record.
            bytes.append(contentsOf: flag.map { character in
                let ascii = character.asciiValue ?? 255
                return ascii == 0 ? 255 : ascii
            })
            bytes.append(0)
        }

        let input = IncrementalBuildKeyInput(
            bytes: bytes,
            fieldCount: UInt64(fields.count),
            targetFieldCount: UInt64(targetFields.count),
            hasStdlibArtifact: options.stdlibLibraryPath != nil,
            includeStdlib: options.includeStdlib,
            stdlibOnly: options.stdlibOnly
        )
        guard let words = LeanParser.runScan(input, capacityBoost: options.frontendFlags.count)?.words,
              words.count >= 3, let manifest = ManifestSource(rawValue: words[0]),
              words[1] <= fields.count, words[2] <= targetFields.count
        else { preconditionFailure("Lean incremental build key planning is unavailable") }

        let targetStart = 3 + Int(words[1])
        let flagsStart = targetStart + Int(words[2])
        precondition(flagsStart <= words.count, "Invalid Lean incremental build key plan")
        let selectedFields = words[3 ..< targetStart].map { fields[Int($0)] }
        let selectedTargetFields = words[targetStart ..< flagsStart].map { targetFields[Int($0)] }
        let selectedFlags = words[flagsStart...].map { options.frontendFlags[Int($0)] }

        let encoder = JSONEncoder()
        func encode(_ value: any Encodable) throws -> String {
            String(decoding: try encoder.encode(value), as: UTF8.self)
        }
        func encodeField(_ field: Field) throws -> String {
            let json: String
            switch field.value {
            case let .json(value):
                guard let value else { preconditionFailure("Lean selected an absent build key field") }
                json = try encode(value)
            case .frontendFlags:
                json = try encode(selectedFlags)
            case .stdlibManifestHash:
                json = try encode(stdlibManifestHash(source: manifest, options: options))
            case .target:
                json = "{" + (try selectedTargetFields.map(encodeField)).joined(separator: ",") + "}"
            }
            return "\"\(field.key)\":\(json)"
        }

        let json = (try? "{" + selectedFields.map(encodeField).joined(separator: ",") + "}") ?? ""
        return StableFNV1a64.hex(json)
    }

    private static func stdlibManifestHash(source: ManifestSource, options: CompilerOptions) -> String {
        switch source {
        case .none:
            return ""
        case .bundled:
            return BundledStdlib.manifestHash(profile: options.stdlibProfile, forWasmTarget: options.target.isWasm)
        case .artifact:
            guard let artifactPath = options.stdlibLibraryPath else {
                preconditionFailure("Lean selected an absent stdlib artifact")
            }
            let manifestPath = URL(fileURLWithPath: artifactPath).appendingPathComponent("manifest.json")
            guard let data = try? Data(contentsOf: manifestPath),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let hash = object["stdlibManifestHash"] as? String,
                  !hash.isEmpty
            else { return "missing" }
            return hash
        }
    }
}
