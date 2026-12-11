extension LeanParser {
    private typealias ListViewMemberPredicate = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafePointer<UInt8>?, Int
    ) -> UInt8
    private typealias ListViewNamePredicate = @convention(c) (UnsafePointer<UInt8>?, Int) -> UInt8

    private static let listViewMemberEntry = featureSymbol(
        "kswiftk_lean_parser_list_view_member_needs_check", as: ListViewMemberPredicate.self
    )
    private static let listViewBridgeEntry = featureSymbol(
        "kswiftk_lean_parser_list_view_bridge_checks_itself", as: ListViewNamePredicate.self
    )
    private static let listViewArgumentEntry = featureSymbol(
        "kswiftk_lean_parser_list_view_argument_needs_check", as: ListViewNamePredicate.self
    )

    static func listViewMemberNeedsCheck(owner: String, member: String) -> Bool {
        guard let entry = listViewMemberEntry else {
            preconditionFailure("Lean ListView member classification is unavailable")
        }
        var owner = owner
        var member = member
        let result = owner.withUTF8 { ownerBytes in
            member.withUTF8 { memberBytes in
                entry(ownerBytes.baseAddress, ownerBytes.count, memberBytes.baseAddress, memberBytes.count)
            }
        }
        precondition(result <= 1, "Lean could not classify the ListView member")
        return result == 1
    }

    static func listViewBridgeChecksItself(_ name: String) -> Bool {
        classifyListViewABIName(name, with: listViewBridgeEntry)
    }

    static func listViewArgumentNeedsCheck(_ name: String) -> Bool {
        classifyListViewABIName(name, with: listViewArgumentEntry)
    }

    private static func classifyListViewABIName(_ name: String, with entry: ListViewNamePredicate?) -> Bool {
        guard let entry else { preconditionFailure("Lean ListView ABI classification is unavailable") }
        var name = name
        let result = name.withUTF8 { entry($0.baseAddress, $0.count) }
        precondition(result <= 1, "Lean could not classify the ListView ABI name")
        return result == 1
    }
}
