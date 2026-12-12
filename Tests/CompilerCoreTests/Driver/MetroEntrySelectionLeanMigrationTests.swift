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

    private func invalidID(_ owners: [Owner]) -> Int? {
        guard case .invalid(let id) = LeanParser.metroEntrySelection(owners: owners) else { return nil }
        return id
    }

    @Test("Depth-first search keeps the first declaration for a JVM key")
    func depthFirstFirstDeclarationWins() {
        let owners = [
            owner([1, 2], []),
            owner([], [method(10, "entry()Ljava/lang/String;")]),
            owner([], [method(11, "entry()Ljava/lang/String;")]),
        ]
        #expect(selectedIDs(owners) == [10])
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

    @Test("Diamond parents are visited once and selected entries are key sorted")
    func diamondAndKeyOrdering() {
        let owners = [
            owner([1, 2], []),
            owner([3], [method(10, "value()I")]),
            owner([3], [method(11, "other()I")]),
            owner([], [method(12, "value()I")]),
        ]
        #expect(selectedIDs(owners) == [11, 10])
    }

    @Test("Invalid entries are rejected in sorted key order")
    func invalidEntriesUseSortedOrder() {
        let owners = [
            owner([], [
                method(10, "z()V", isUnit: true),
                method(11, "a()Ljava/lang/String;", isSuspend: true),
                method(12, "m(I)Ljava/lang/String;", parameterCount: 1),
            ]),
        ]
        #expect(invalidID(owners) == 11)
    }
}
