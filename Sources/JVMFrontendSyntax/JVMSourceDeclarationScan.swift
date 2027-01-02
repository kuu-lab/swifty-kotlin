import CompilerSyntaxModel

/// Collects source-declared JVM class names from the ordinary syntax tree.
/// The shared parser and name extraction remain authoritative in Core;
/// this frontend walk owns package selection and nested binary names.
package enum JVMSourceDeclarationScan {
    package enum Role {
        case packageHeader, nominal, body, other
    }

    package static func collect(
        root: NodeID,
        children: (NodeID) -> [NodeID],
        role: (NodeID) -> Role,
        packageName: (NodeID) -> String,
        declarationName: (NodeID) -> String
    ) -> (package: String, classes: Set<String>) {
        let topLevel = children(root)
        let packageHeader = topLevel.first { role($0) == .packageHeader }
        let package = packageHeader.map(packageName) ?? ""
        var classes: Set<String> = []
        func collect(_ node: NodeID, prefix: String) {
            switch role(node) {
            case .nominal:
                let name = declarationName(node)
                guard !name.isEmpty else { return }
                let binaryName = prefix + name
                classes.insert(binaryName)
                for body in children(node) where role(body) == .body {
                    for child in children(body) {
                        collect(child, prefix: binaryName + "$")
                    }
                }
            default: break
            }
        }
        for node in topLevel { collect(node, prefix: package.isEmpty ? "" : package + "/") }
        return (package, classes)
    }
}
