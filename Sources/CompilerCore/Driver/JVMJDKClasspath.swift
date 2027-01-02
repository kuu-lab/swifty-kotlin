import Foundation
import JVMFrontendSyntax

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

        let plan = ctx.options.stdlibOnly
            ? ExtractionPlan(patterns: requiredClasses.sorted().map { "glob:**/\($0).class" },
                             requiredLazyClassNames: requiredClasses)
            : extractionPlan(for: ctx.sourceManager, requiredClasses: requiredClasses)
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
        let plan = JVMJDKSourceImportPlan.extractionPlan(
            for: sources, requiredClasses: requiredClasses,
            packagePaths: LeanJVMJDKImportPlanning.packagePaths(for:),
            select: importSelection
        )
        return ExtractionPlan(patterns: plan.patterns, requiredLazyClassNames: plan.requiredLazyClassNames)
    }

    static func extractClasses(image: URL, jimage: URL, patterns: [String]) throws -> [ClassFile] {
        let temporaryRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("kswiftk-jvm-jdk-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temporaryRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporaryRoot) }

        do {
            _ = try CommandRunner.run(
                executable: jimage.path,
                arguments: ["extract", "--include", patterns.joined(separator: ","), "--dir", temporaryRoot.path, image.path],
                timeout: 600
            )
        } catch CommandRunnerError.nonZeroExit(let result) {
            throw JVMFrontendError(message: "Cannot extract JDK classes from \(image.path): \(result.stderr)")
        } catch {
            throw JVMFrontendError(message: "Cannot run JDK jimage: \(error)")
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

    static func importedPaths(in source: String) -> Set<String> {
        JVMJDKSourceImportPlan.importedPaths(in: source)
    }

    static func usesKotlinPath(in source: String) -> Bool {
        JVMJDKSourceImportPlan.usesKotlinPath(in: source, select: importSelection)
    }

    private static func importSelection(_ path: String, _ package: String) -> JVMJDKSourceImportPlan.Selection {
        let selection = LeanJVMJDKImportPlanning.selection(for: path, package: package)
        return (selection.usesKotlinPath, selection.recursiveImport, selection.includeConcurrentParent)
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
