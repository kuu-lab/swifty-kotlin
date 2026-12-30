import Foundation

struct JVMJDKClasspath {
    struct ClassFile: Codable {
        let path: String
        let contents: Data
    }

    struct ExtractionPlan {
        let patterns: [String]
        let requiredLazyClassNames: Set<String>
    }

    let classFiles: [ClassFile]
    let requiredLazyClassNames: Set<String>

    static func prepare(for ctx: CompilationContext, requiredClasses: Set<String> = []) throws -> JVMJDKClasspath {
        guard let javaHome = locateJavaHome() else { return empty }
        let image = javaHome.appendingPathComponent("lib/modules")
        let jimage = javaHome.appendingPathComponent("bin/jimage")
        guard FileManager.default.fileExists(atPath: image.path),
              FileManager.default.isExecutableFile(atPath: jimage.path)
        else { return empty }

        let plan = extractionPlan(for: ctx.sourceManager, requiredClasses: requiredClasses)
        let classFiles = try JVMJDKClasspathCache.load(image: image, jimage: jimage, patterns: plan.patterns) {
            if let classFiles = JVMJDKImageReader.read(image: image, jimage: jimage, patterns: plan.patterns) {
                return classFiles
            }
            return try extractClasses(image: image, jimage: jimage, patterns: plan.patterns)
        }
        return JVMJDKClasspath(classFiles: classFiles, requiredLazyClassNames: plan.requiredLazyClassNames)
    }

    static func extractionPlan(for sourceManager: SourceManager, requiredClasses: Set<String> = []) -> ExtractionPlan {
        let sources = sourceManager.fileIDs().lazy
            .filter { sourceManager.origin(of: $0) == .user }
            .map { String(decoding: sourceManager.contents(of: $0), as: UTF8.self) }
        return extractionPlan(for: sources, requiredClasses: requiredClasses)
    }

    static func extractionPlan(for sources: some Sequence<String>, requiredClasses: Set<String> = []) -> ExtractionPlan {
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
                let importedPackages = packagePaths(for: path)
                let selection = importSelection(for: path, package: importedPackages.first ?? "")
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
        return ExtractionPlan(patterns: patterns, requiredLazyClassNames: requiredLazyClassNames)
    }

    private static func extractClasses(image: URL, jimage: URL, patterns: [String]) throws -> [ClassFile] {
        let temporaryRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("kswiftk-jvm-jdk-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temporaryRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporaryRoot) }

        let process = Process()
        process.executableURL = jimage
        process.arguments = ["extract", "--include", patterns.joined(separator: ","), "--dir", temporaryRoot.path, image.path]
        let errorPipe = Pipe()
        process.standardError = errorPipe
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            throw JVMFrontendError(message: "Cannot run JDK jimage: \(error)")
        }
        let errorText = String(decoding: errorPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        guard process.terminationStatus == 0 else {
            throw JVMFrontendError(message: "Cannot extract JDK classes from \(image.path): \(errorText)")
        }

        let moduleDirectories = try FileManager.default.contentsOfDirectory(
            at: temporaryRoot, includingPropertiesForKeys: [.isDirectoryKey]
        ).filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        var classFiles: [ClassFile] = []
        for module in moduleDirectories {
            try JVMClasspathIndex.forEachClassFile(inDirectory: module) { file, path in
                classFiles.append(ClassFile(path: path, contents: try Data(contentsOf: file)))
            }
        }
        return classFiles
    }

    private static var empty: JVMJDKClasspath {
        JVMJDKClasspath(classFiles: [], requiredLazyClassNames: [])
    }

    // Kotlin identifiers may be backtick-escaped (mandatory for keyword
    // segments such as `annotation` in `javax.`annotation`.processing.Generated`).
    // The reference scan must see through the escapes; captures are normalized
    // by packagePaths(for:) which strips the backticks.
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

    static func importedPaths(in source: String) -> Set<String> {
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

    private static func importSelection(for path: String, package: String) -> JVMJDKImportSelectionResult {
        var bytes = Array(path.utf8)
        let pathLength = UInt64(bytes.count)
        bytes.append(contentsOf: package.utf8)
        return requireLeanResult(LeanParser.runScan(JVMJDKImportSelectionInput(bytes: bytes, pathLength: pathLength)))
    }

    static func usesKotlinPath(in source: String) -> Bool {
        importedPaths(in: source).contains { importSelection(for: $0, package: "").usesKotlinPath }
    }

    static func packagePaths(for path: String) -> Set<String> {
        let components = path
            .replacingOccurrences(of: "`", with: "")
            .split(separator: ".")
            .map(String.init)
        let input = JVMJDKPackageBoundaryInput(uppercaseFlags: components.map {
            $0.first?.isUppercase == true ? 1 : 0
        })
        guard let result = LeanParser.runScan(input),
              let packageEnd = Int(exactly: result.packageEnd),
              packageEnd == 0 || (packageEnd >= 2 && packageEnd < components.count)
        else {
            preconditionFailure("Lean JDK package boundary selection did not return a valid result")
        }
        guard packageEnd != 0 else { return [] }
        return [components.prefix(packageEnd).joined(separator: "/")]
    }

    private static func locateJavaHome() -> URL? {
        let fileManager = FileManager.default
        if let configured = ProcessInfo.processInfo.environment["JAVA_HOME"], !configured.isEmpty {
            let home = URL(fileURLWithPath: configured).standardizedFileURL
            if fileManager.fileExists(atPath: home.appendingPathComponent("lib/modules").path) {
                return home
            }
        }

        for path in (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":") {
            let java = URL(fileURLWithPath: String(path)).appendingPathComponent("java")
            guard fileManager.isExecutableFile(atPath: java.path) else { continue }
            let resolved = java.resolvingSymlinksInPath().standardizedFileURL
            let home = resolved.deletingLastPathComponent().deletingLastPathComponent()
            if fileManager.fileExists(atPath: home.appendingPathComponent("lib/modules").path) {
                return home
            }
        }

        return nil
    }
}
