import Foundation

/// `group:artifact` identity of a Maven module, independent of version.
package struct MavenModuleID: Hashable, Comparable, Sendable, CustomStringConvertible {
    package let group: String
    package let artifact: String

    package init(group: String, artifact: String) {
        self.group = group
        self.artifact = artifact
    }

    package var description: String { "\(group):\(artifact)" }

    package static func < (lhs: Self, rhs: Self) -> Bool { lhs.description < rhs.description }
}

/// `group:artifact:version` as given to `--android-dependency`.
package struct MavenCoordinate: Hashable, Sendable, CustomStringConvertible {
    package let module: MavenModuleID
    package let version: String

    package init(module: MavenModuleID, version: String) {
        self.module = module
        self.version = version
    }

    package init?(parsing text: String) {
        guard let parts = LeanParser.splitMavenCoordinate(text) else { return nil }
        let group = String(parts.group)
        let artifact = String(parts.artifact)
        let version = String(parts.version)
        // Foundation's substring search can match a slash inside a Character, depending on the host.
        guard !group.contains("/"), !artifact.contains("/"), !version.contains("/") else { return nil }
        self.init(module: MavenModuleID(group: group, artifact: artifact), version: version)
    }

    package var description: String { "\(module):\(version)" }

    /// Repository-relative directory: `androidx/core/core/1.13.1`.
    package var directory: String {
        module.group.replacingOccurrences(of: ".", with: "/") + "/\(module.artifact)/\(version)"
    }

    package func fileName(_ suffix: String) -> String { "\(module.artifact)-\(version)\(suffix)" }
}

/// Version ordering used for conflict resolution. It follows Gradle's
/// rules (the resolver Android builds use) rather than Maven's: parts split
/// at `.`, `-`, `_`, `+` and digit/letter boundaries; numeric parts compare
/// numerically and rank above words; `dev` < other words < `rc` <
/// `snapshot` < `final` < `ga` < `release` < `sp`. A trailing word makes a
/// version older (`1.0-alpha01` < `1.0`), a trailing number newer.
package enum MavenVersion {
    package static func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        LeanParser.compareMavenVersions(encode(lhs), encode(rhs))
    }

    package static func isNewer(_ lhs: String, than rhs: String) -> Bool {
        compare(lhs, rhs) == .orderedDescending
    }

    static func encode(_ version: String) -> [UInt64] {
        var parts: [UInt64] = []
        var current = ""
        var currentIsDigit: Bool?

        func flushPart() {
            guard !current.isEmpty else { return }
            // Preserve Swift's Int overflow behavior and canonical string ordering.
            if let number = Int(current) {
                parts.append(0)
                parts.append(UInt64(number))
            } else {
                let key = current.lowercased().precomposedStringWithCanonicalMapping.utf8
                parts.append(UInt64(key.count))
                parts.append(contentsOf: key.lazy.map(UInt64.init))
            }
            current = ""
        }

        for character in version {
            if ".-_+".contains(character) {
                flushPart()
                currentIsDigit = nil
                continue
            }
            let isDigit = character.isASCII && character.isNumber
            if let previous = currentIsDigit, previous != isDigit {
                flushPart()
            }
            current.append(character)
            currentIsDigit = isDigit
        }
        flushPart()
        return parts
    }
}
