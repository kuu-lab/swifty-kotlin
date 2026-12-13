import Testing
@testable import CompilerCore

@Suite("Metro entry selection Lean migration")
struct MetroEntrySelectionLeanMigrationTests {
    private typealias Method = (id: UInt64, key: String, isAbstract: Bool, isSuspend: Bool, parameterCount: UInt64, isUnit: Bool)
    private typealias Owner = (interfaces: [UInt64], methods: [Method])

    private func method(
        _ id: UInt64,
        _ key: String,
        isAbstract: Bool = true,
        isSuspend: Bool = false,
        parameterCount: UInt64 = 0,
        isUnit: Bool = false
    ) -> Method {
        (id: id, key: key, isAbstract: isAbstract, isSuspend: isSuspend, parameterCount: parameterCount, isUnit: isUnit)
    }

    private func owner(_ interfaces: [UInt64], _ methods: [Method]) -> Owner {
        (interfaces: interfaces, methods: methods)
    }

    private func selectedIDs(_ owners: [Owner]) -> [Int]? {
        guard case .success(let ids) = LeanParser.metroEntrySelection(owners: owners) else { return nil }
        return ids
    }

    @Test("A concrete declaration hides the inherited abstract declaration")
    func concreteHidesInheritedAbstract() {
        let owners = [
            owner([1], []),
            owner([2], [method(10, "entry()Ljava/lang/String;", isAbstract: false)]),
            owner([], [method(11, "entry()Ljava/lang/String;")]),
        ]
        #expect(selectedIDs(owners) == [])
    }

    @Test("Selected and invalid entry IDs decode through the Lean result")
    func selectedAndInvalidResultsDecode() {
        let selected = [
            owner([1, 2], []),
            owner([], [method(10, "entry()Ljava/lang/String;")]),
            owner([], [method(11, "entry()Ljava/lang/String;")]),
        ]
        #expect(selectedIDs(selected) == [10])

        let invalid = [
            owner([], [
                method(10, "z()V", isUnit: true),
                method(11, "a()Ljava/lang/String;", isSuspend: true),
                method(12, "m(I)Ljava/lang/String;", parameterCount: 1),
            ]),
        ]
        guard case .invalid(let id) = LeanParser.metroEntrySelection(owners: invalid) else {
            Issue.record("Expected an invalid entry")
            return
        }
        #expect(id == 11)
    }
}
