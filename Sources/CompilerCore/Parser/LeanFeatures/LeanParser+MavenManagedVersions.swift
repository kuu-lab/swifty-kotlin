import Foundation

extension LeanParser {
    private static let mavenManagedVersionsEntry = featureSymbol(
        "kswiftk_lean_parser_maven_managed_versions", as: WordPlan.self
    )

    /// Merges parent, explicit, and import-ordered BOM dependency-management
    /// entries in Lean. Module and version strings are interned only for this
    /// call; the returned first-hit association list is decoded back into a map.
    static func mavenManagedVersionMerge(
        inherited: [MavenModuleID: String],
        explicit: [MavenModuleID: String],
        boms: [[MavenModuleID: String]]
    ) -> [MavenModuleID: String]? {
        guard let entry = mavenManagedVersionsEntry else { return nil }

        var moduleIDs: [MavenModuleID: Int] = [:]
        var modules: [MavenModuleID] = []
        var versionIDs: [String: Int] = [:]
        var versions: [String] = []
        func moduleID(_ module: MavenModuleID) -> Int {
            if let existing = moduleIDs[module] { return existing }
            let id = modules.count
            moduleIDs[module] = id
            modules.append(module)
            return id
        }
        func versionID(_ version: String) -> Int {
            if let existing = versionIDs[version] { return existing }
            let id = versions.count
            versionIDs[version] = id
            versions.append(version)
            return id
        }
        func appendEntries(_ entries: [MavenModuleID: String], to input: inout [UInt64]) {
            for (module, version) in entries {
                input.append(UInt64(moduleID(module)))
                input.append(UInt64(versionID(version)))
            }
        }

        var input: [UInt64] = [UInt64(inherited.count), UInt64(explicit.count), UInt64(boms.count)]
        appendEntries(inherited, to: &input)
        appendEntries(explicit, to: &input)
        for bom in boms {
            input.append(UInt64(bom.count))
            appendEntries(bom, to: &input)
        }

        // Lean emits exactly the input entries plus one count word; the input's
        // section headers already provide enough spare capacity.
        var output = [UInt64](repeating: 0, count: input.count + 2)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                guard let inputBase = inputBuffer.baseAddress, let outputBase = outputBuffer.baseAddress else {
                    return UInt64.max
                }
                return entry(inputBase, inputBuffer.count, outputBase, outputBuffer.count)
            }
        }
        guard written != UInt64.max, written >= 1, written <= UInt64(output.count),
              output[0] <= UInt64(Int.max), written == output[0] * 2 + 1
        else { return nil }

        var result: [MavenModuleID: String] = [:]
        let entryCount = Int(output[0])
        for index in 0..<entryCount {
            let moduleWord = output[index * 2 + 1]
            let versionWord = output[index * 2 + 2]
            guard moduleWord < UInt64(modules.count), versionWord < UInt64(versions.count) else { return nil }
            let module = modules[Int(moduleWord)]
            // Duplicate entries are part of the priority-ordered association
            // list; first-hit lookup is the merged function proved in Lean.
            if result[module] == nil {
                result[module] = versions[Int(versionWord)]
            }
        }
        return result
    }
}
