@testable import CompilerCore
import Testing

@Suite
struct JVMCharSequenceInteropPlanTests {
    private typealias Planner = JVMCharSequenceInteropPlan

    private let inherited: [Planner.SupertypeNode] = [
        .init(isCharSequence: false, parents: [1, 1]),
        .init(isCharSequence: false, parents: [0, 2]),
        .init(isCharSequence: true, parents: []),
    ]

    @Test
    func skipsUnrelatedClassesAndRootWithoutInheritance() throws {
        let graphs: [[Planner.SupertypeNode]] = [
            [.init(isCharSequence: true, parents: [])],
            [
                .init(isCharSequence: false, parents: [1]),
                .init(isCharSequence: false, parents: [0]),
                .init(isCharSequence: true, parents: []),
            ],
        ]
        for graph in graphs {
            let found = try Planner.forwarders(
                graph: graph,
                isInterface: false,
                methods: [method()],
                properties: [("length", getter())],
                existing: []
            )
            #expect(found.isEmpty)
        }
    }

    @Test
    func picksFirstExactTargetsInBridgeOrder() throws {
        let found = try Planner.forwarders(
            graph: inherited,
            isInterface: false,
            methods: [
                method("at"),
                method(parameters: []),
                method(parameters: [.int, .int]),
                method(parameters: [.uint]),
                method(result: .int),
                method(),
                method(),
            ],
            properties: [
                ("size", getter()),
                ("length", method(parameters: [.int], result: .int)),
                ("length", getter(result: .uint)),
                ("length", getter()),
                ("length", getter()),
            ],
            existing: []
        )
        #expect(found == [.init(bridge: .charAt, targetIndex: 5), .init(bridge: .length, targetIndex: 3)])
    }

    @Test(arguments: [false, true])
    func abstractFirstMatchRemainsTheTargetForClassesOnly(isInterface: Bool) throws {
        let found = try Planner.forwarders(
            graph: inherited,
            isInterface: isInterface,
            methods: [method(isAbstract: true), method()],
            properties: [("length", getter(isAbstract: true)), ("length", getter())],
            existing: []
        )
        #expect(found == (isInterface ? [] : [
            .init(bridge: .charAt, targetIndex: 0),
            .init(bridge: .length, targetIndex: 0),
        ]))
    }

    @Test
    func suppressesOnlyTheExactExistingBridgeSignature() throws {
        let charAt = JVMFunctionReference(name: "charAt", parameters: [.int], result: .char)
        let lengthOverload = JVMFunctionReference(name: "length", parameters: [.int], result: .int)
        let differentReturn = JVMFunctionReference(name: "length", parameters: [], result: .long)
        let found = try Planner.forwarders(
            graph: inherited,
            isInterface: true,
            methods: [method(), method()],
            properties: [("length", getter())],
            existing: [charAt, lengthOverload, charAt, differentReturn].map { ($0.name, $0.descriptor) }
        )
        #expect(found == [.init(bridge: .length, targetIndex: 0)])

        let bothOccupied = try Planner.forwarders(
            graph: inherited,
            isInterface: true,
            methods: [method()],
            properties: [("length", getter())],
            existing: [charAt, JVMFunctionReference(name: "length", parameters: [], result: .int)].map { ($0.name, $0.descriptor) }
        )
        #expect(bothOccupied.isEmpty)
    }

    private func method(
        _ name: String = "get",
        parameters: [JVMValueType] = [.int],
        result: JVMValueType = .char,
        isAbstract: Bool = false
    ) -> JVMForeignMethod {
        JVMForeignMethod(
            owner: "SequenceImpl",
            name: name,
            descriptor: JVMFunctionReference(name: name, parameters: parameters, result: result).descriptor,
            parameters: parameters,
            result: result,
            isStatic: false,
            isInterface: false,
            isAbstract: isAbstract
        )
    }

    private func getter(result: JVMValueType = .int, isAbstract: Bool = false) -> JVMForeignMethod {
        method("getLength", parameters: [], result: result, isAbstract: isAbstract)
    }
}
