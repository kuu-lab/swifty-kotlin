/// A catalog declaration supplies its authored source eligibility facts.
/// Physical bindings and resource ownership are not part of this contract.
package protocol JVMCatalogSourceDeclaration: Sendable {
    var excludeFromStdlibBuild: Bool { get }
    var onlyForStdlibBuild: Bool? { get }
    var consumerIdentifiers: Set<String>? { get }
    var consumerCapability: JVMCatalogSourceSelection.ConsumerCapability? { get }
}

/// Owns the source declaration selection policy, preserving manifest order.
/// The caller supplies source observations, not a second selection policy.
package enum JVMCatalogSourceSelection {
    package enum ConsumerCapability: String, Decodable, Sendable {
        case kotlinPath
    }

    package static func select<Declaration: JVMCatalogSourceDeclaration>(
        _ declarations: [Declaration],
        stdlibOnly: Bool,
        sourceReferences: (Set<String>) -> Set<String>,
        usesKotlinPath: () -> Bool
    ) -> [Declaration] {
        let optionalIdentifiers = Set(declarations.flatMap { $0.consumerIdentifiers ?? [] })
        let referencedIdentifiers = stdlibOnly ? [] : sourceReferences(optionalIdentifiers)
        let pathAvailable = !stdlibOnly
            && declarations.contains { $0.consumerCapability == .kotlinPath }
            && usesKotlinPath()
        return declarations.filter { declaration in
            if stdlibOnly && declaration.excludeFromStdlibBuild { return false }
            if !stdlibOnly && declaration.onlyForStdlibBuild == true { return false }
            if !stdlibOnly, !declaration.isAvailableToConsumer(usesKotlinPath: pathAvailable) {
                return false
            }
            if let identifiers = declaration.consumerIdentifiers,
               !stdlibOnly, identifiers.isDisjoint(with: referencedIdentifiers) { return false }
            return true
        }
    }
}

package extension JVMCatalogSourceDeclaration {
    func isAvailableToConsumer(usesKotlinPath: Bool) -> Bool {
        switch consumerCapability {
        case .kotlinPath: usesKotlinPath
        case nil: true
        }
    }
}
