@testable import CompilerCore
import Testing

struct JVMGlanceActivityTargetScalarTests {
    private let facade = "androidx/glance/action/StartActivityActionKt"
    private let name = "actionStartActivity"
    private let reified = "(Landroidx/glance/action/ActionParameters;)Landroidx/glance/action/Action;"
    private let ordinary = "(Ljava/lang/Class;Landroidx/glance/action/ActionParameters;)Landroidx/glance/action/Action;"
    private let defaults = "(Ljava/lang/Class;Landroidx/glance/action/ActionParameters;ILjava/lang/Object;)Landroidx/glance/action/Action;"

    @Test func projectsDifferentRowTypesInOrderAndRetainsFirstMatches() throws {
        var trace: [String] = []
        func read<Value>(_ key: String, _ value: Value) -> Value {
            trace.append(key)
            return value
        }
        let scanned = LeanJVMGlanceActivityTargets.scan(
            ordinaryMethods: [0, 1, 2, 3, 4],
            defaultArgumentMethods: ["miss", "first", "second"],
            ordinaryOwner: { read("owner:\($0)", $0 == 1 ? "不正" : facade) },
            ordinaryName: { read("name:\($0)", name) },
            ordinaryDescriptor: { read("descriptor:\($0)", $0 == 0 || $0 == 3 ? ordinary : reified) },
            ordinaryIsStatic: { read("static:\($0)", $0 != 0) },
            defaultName: { read("defaultName:\($0)", name + "$default") },
            defaultDescriptor: { read("defaultDescriptor:\($0)", $0 == "miss" ? "()V" : defaults) }
        )
        let target = try #require(scanned)
        let selection = try #require(target.complete)
        #expect(selection.reified == 2)
        #expect(selection.ordinary == 3)
        #expect(selection.defaults == 1)
        var expected: [String] = []
        for index in 0 ..< 5 {
            expected += ["owner:\(index)", "name:\(index)", "descriptor:\(index)", "static:\(index)"]
        }
        for row in ["miss", "first", "second"] {
            expected += ["defaultName:\(row)", "defaultDescriptor:\(row)"]
        }
        #expect(trace == expected)
    }

    @Test func incompleteScanPreservesMissingIndices() throws {
        var defaultReads = 0
        let scanned = LeanJVMGlanceActivityTargets.scan(
            ordinaryMethods: [0],
            defaultArgumentMethods: [Int](),
            ordinaryOwner: { _ in facade },
            ordinaryName: { _ in name },
            ordinaryDescriptor: { _ in ordinary },
            ordinaryIsStatic: { _ in true },
            defaultName: { _ in defaultReads += 1; return name },
            defaultDescriptor: { _ in defaultReads += 1; return defaults }
        )
        let target = try #require(scanned)
        #expect(target.reifiedIndex == nil)
        #expect(target.ordinaryIndex == 0)
        #expect(target.defaultIndex == nil)
        #expect(target.complete == nil)
        #expect(defaultReads == 0)
    }
}
