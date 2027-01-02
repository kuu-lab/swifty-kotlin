import Foundation

/// Source-level import scanning and extraction-plan assembly, separate from
/// loading JDK images, classfiles, or the shared package/selection authority.
package enum JVMJDKSourceImportPlan {
    package typealias Selection = (usesKotlinPath: Bool, recursiveImport: Bool, includeConcurrentParent: Bool)

    package static func extractionPlan(
        for sources: some Sequence<String>, requiredClasses: Set<String> = [],
        packagePaths: (String) -> Set<String>,
        select: (String, String) -> Selection
    ) -> (patterns: [String], requiredLazyClassNames: Set<String>) {
        // java.lang is always needed; java.math is required by the injected
        // Kotlin BigDecimal operator declarations even when user code does not
        // import java.math itself.
        var packages: Set<String> = ["java/lang", "java/math"]
        var recursivePackages: Set<String> = []
        // The bundled kotlin.collections.RandomAccess alias refers to the
        // real JDK marker even when the user's source contains no imports.
        var requiredLazyClassNames: Set<String> = ["java/net/URL", "java/util/RandomAccess"]
        var importPatterns: [(expression: NSRegularExpression, group: Int)]?
        for source in sources {
            let patterns = importPatterns ?? makeImportPatterns()
            importPatterns = patterns
            for path in importedPaths(in: source, patterns: patterns) {
                let importedPackages = packagePaths(path)
                let selection = select(path, importedPackages.first ?? "")
                if selection.usesKotlinPath {
                    recursivePackages.insert("java/nio")
                    requiredLazyClassNames.insert("java/nio/file/Path")
                    continue
                }
                packages.formUnion(importedPackages)
                if selection.recursiveImport {
                    recursivePackages.formUnion(importedPackages)
                }
                if selection.includeConcurrentParent {
                    packages.insert("java/util")
                }
            }
        }

        var patterns = packages.sorted().map { "glob:**/\($0)/*.class" }
            + recursivePackages.sorted().map { "glob:**/\($0)/**/*.class" }
        patterns += [
            "glob:**/java/util/Iterator.class", "glob:**/java/io/Closeable.class",
            "glob:**/java/net/URL.class", "glob:**/java/util/RandomAccess.class",
        ]
        for name in requiredClasses.sorted() {
            let package = name.split(separator: "/").dropLast().joined(separator: "/")
            guard !packages.contains(package),
                  !recursivePackages.contains(where: { package == $0 || package.hasPrefix($0 + "/") })
            else { continue }
            let pattern = "glob:**/\(name).class"
            if !patterns.contains(pattern) { patterns.append(pattern) }
        }
        requiredLazyClassNames.formUnion(requiredClasses)
        return (patterns, requiredLazyClassNames)
    }

    // Kotlin identifiers may be backtick-escaped (mandatory for keyword
    // segments such as `annotation` in `javax.`annotation`.processing.Generated`).
    // The reference scan must see through the escapes; captures are normalized
    // by the caller’s package-path authority which strips the backticks.
    private static let pathSegmentPattern = "(?:[A-Za-z_][A-Za-z0-9_]*|`[^`\\n]+`)"
    private static let dottedPathPattern = pathSegmentPattern + "(?:\\." + pathSegmentPattern + ")*"

    private static func makeImportPatterns() -> [(expression: NSRegularExpression, group: Int)] {
        [
            (try! NSRegularExpression(
                pattern: "(?m)^[ \\t]*import[ \\t]+(" + dottedPathPattern + "(?:\\.\\*)?)(?:[ \\t]+as[ \\t]+" + pathSegmentPattern + ")?[ \\t]*(?://.*)?$"
            ), 1),
            (try! NSRegularExpression(
                pattern: "(?m)^[ \\t]*package[ \\t]+(" + dottedPathPattern + ")"
            ), 1),
            (try! NSRegularExpression(
                pattern: "\\b(?:java|javax)\\." + dottedPathPattern
            ), 0),
            (try! NSRegularExpression(
                pattern: #"\bkotlin\.io\.path(?:\.[A-Za-z_][A-Za-z0-9_]*|\.\*)|\bkotlin\.io\.Path\b"#
            ), 0)
        ]
    }

    package static func importedPaths(in source: String) -> Set<String> {
        importedPaths(in: source, patterns: makeImportPatterns())
    }

    private static func importedPaths(
        in source: String, patterns: [(expression: NSRegularExpression, group: Int)]
    ) -> Set<String> {
        let range = NSRange(source.startIndex..., in: source)
        var paths: Set<String> = []
        for (pattern, group) in patterns {
            for match in pattern.matches(in: source, range: range) {
                if let matchRange = Range(match.range(at: group), in: source) {
                    paths.insert(String(source[matchRange]))
                }
            }
        }
        return paths
    }

    package static func usesKotlinPath(in source: String, select: (String, String) -> Selection) -> Bool {
        importedPaths(in: source).contains { select($0, "").usesKotlinPath }
    }
}
