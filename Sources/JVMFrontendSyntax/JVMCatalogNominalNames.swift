import Foundation

/// Finds authored package-qualified nominal names in the catalog's source
/// units. The owner selects the source units; this scan has no context,
/// classpath index, or filename-based provenance authority.
package enum JVMCatalogNominalNames {
    package static func collect<S: Sequence>(sources: () -> S) throws -> Set<String> where S.Element == Data {
        let package = try NSRegularExpression(pattern: #"(?m)^\s*package\s+([A-Za-z_][A-Za-z0-9_.]*)"#)
        let nominal = try NSRegularExpression(pattern: #"(?m)^\s*(?:(?:public|private|internal|protected|open|abstract|sealed|data|enum|annotation|value|fun)\s+)*(?:class|interface|object|typealias)\s+([A-Za-z_][A-Za-z0-9_]*)"#)
        var names: Set<String> = []
        for contents in sources() {
            let source = String(decoding: contents, as: UTF8.self) as NSString
            let range = NSRange(location: 0, length: source.length)
            guard let match = package.firstMatch(in: source as String, range: range) else { continue }
            let prefix = source.substring(with: match.range(at: 1)).replacingOccurrences(of: ".", with: "/")
            for match in nominal.matches(in: source as String, range: range) { names.insert(prefix + "/" + source.substring(with: match.range(at: 1))) }
        }
        return names
    }
}
