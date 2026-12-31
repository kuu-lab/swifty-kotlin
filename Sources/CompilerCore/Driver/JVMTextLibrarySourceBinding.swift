/// The ABI facts retained for an injected stdlib declaration's FileID.
/// Catalog paths, source selection, and resource ownership stay with the
/// catalog reader; lowering needs only these resolved binding contracts.
struct JVMTextLibrarySourceBinding: Sendable {
    enum LegacyMembers: String, Decodable, Sendable {
        case nominalMembers
        case collections
        case regex
    }

    /// Exact public static final companion field of a catalog-owned nominal.
    struct CompanionSingletonField: Decodable, Equatable, Sendable {
        let owner: String
        let name: String
        let companion: String
    }

    let companionSingletonField: CompanionSingletonField?
    let runtimeFacade: String?
    let legacyFunctionFacade: String?
    let legacyFunctionFacadeOverrides: [String: String]?
    let legacyTextLibraryBinding: LegacyMembers?
    let inlineBodyOnly: Bool
    let publicInlineFacadeReferences: Bool
}
