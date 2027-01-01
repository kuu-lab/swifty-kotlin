import Foundation

package enum LeanJVMJDKImportPlanning {
    package struct Selection {
        package let usesKotlinPath: Bool
        package let recursiveImport: Bool
        package let includeConcurrentParent: Bool
    }

    package static func selection(for path: String, package: String) -> Selection {
        var bytes = Array(path.utf8)
        let pathLength = UInt64(bytes.count)
        bytes.append(contentsOf: package.utf8)
        let result = requireLeanResult(LeanParser.runScan(JVMJDKImportSelectionInput(bytes: bytes, pathLength: pathLength)))
        return Selection(
            usesKotlinPath: result.usesKotlinPath, recursiveImport: result.recursiveImport,
            includeConcurrentParent: result.includeConcurrentParent
        )
    }

    package static func packagePaths(for path: String) -> Set<String> {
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
}
