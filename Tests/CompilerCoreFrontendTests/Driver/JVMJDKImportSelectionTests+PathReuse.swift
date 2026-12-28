@testable import CompilerCore
import Testing

extension JVMJDKImportSelectionTests {
    @Test
    func repeatedSourcePlansPreserveCapturesAndSinglePassOrder() {
        let sources = [
            "",
            "package fixture\nimport java.util.* // trailing\nimport javax.`annotation`.processing.Generated as Marker",
            "import java.nio.`Étage😀`.Nested.*\nfun f() = java.util.concurrent.atomic.AtomicInteger()",
            "import kotlin.io.Path as FilePath\n// java.time.Instant\nfun f() = kotlin.io.path.absolute()",
            "import java.util.* // trailing",
        ]
        #expect(JVMJDKClasspath.importedPaths(in: sources[1]) == [
            "fixture", "java.util.*", "java.util", "javax.`annotation`.processing.Generated",
        ])
        #expect(JVMJDKClasspath.importedPaths(in: sources[2]) == [
            "java.nio.`Étage😀`.Nested.*", "java.nio.`Étage😀`.Nested", "java.util.concurrent.atomic.AtomicInteger",
        ])
        #expect(JVMJDKClasspath.importedPaths(in: sources[3]) == [
            "kotlin.io.Path", "java.time.Instant", "kotlin.io.path.absolute",
        ])
        let isolated = sources.map { JVMJDKClasspath.extractionPlan(for: [$0]) }
        var visits: [Int] = []
        let lazySources = sources.indices.lazy.map { index in
            visits.append(index)
            return sources[index]
        }
        let plan = JVMJDKClasspath.extractionPlan(for: lazySources)
        #expect(visits == Array(sources.indices))
        #expect(Set(plan.patterns) == Set(isolated.flatMap(\.patterns)))
        #expect(plan.requiredLazyClassNames == Set(isolated.flatMap(\.requiredLazyClassNames)))
        #expect(plan.patterns == JVMJDKClasspath.extractionPlan(for: sources.reversed()).patterns)
        let empty = JVMJDKClasspath.extractionPlan(for: [String]())
        #expect(empty.patterns == isolated[0].patterns)
        #expect(empty.requiredLazyClassNames == isolated[0].requiredLazyClassNames)
    }
}
