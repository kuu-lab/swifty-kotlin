enum LeanReifiedTypeTokenCapture {
    private enum TypeShape: UInt64 {
        case other = 0
        case typeParameter = 1
        case classType = 2
        case functionType = 3
        case kClassType = 4
        case intersection = 5
    }

    private enum EdgeShape: UInt64 {
        case invariant = 0
        case out = 1
        case `in` = 2
        case star = 3
        case contextReceiver = 4
        case receiver = 5
        case parameter = 6
        case result = 7
        case kClassArgument = 8
        case intersectionMember = 9
    }

    private struct Edge {
        let shape: EdgeShape
        let target: Int?
    }

    private struct Node {
        let shape: TypeShape
        let symbol: SymbolID?
        let reified: Bool
        let edges: [Edge]
    }

    private struct GraphBuilder {
        let types: TypeSystem
        let symbols: SymbolTable
        var indexes: [TypeID: Int] = [:]
        var typeIDs: [TypeID] = []
        var nodes: [Node] = []

        mutating func intern(_ original: TypeID) -> Int {
            let type = types.makeNonNullable(original)
            if let index = indexes[type] { return index }
            let index = typeIDs.count
            indexes[type] = index
            typeIDs.append(type)
            nodes.append(Node(shape: .other, symbol: nil, reified: false, edges: []))
            return index
        }

        mutating func addEdge(_ shape: EdgeShape, to type: TypeID) -> Edge {
            Edge(shape: shape, target: intern(type))
        }

        mutating func build(_ roots: [TypeID]) -> (input: [UInt64], nodeCount: Int) {
            var rootIndices: [Int] = []
            for root in roots { rootIndices.append(intern(root)) }
            var cursor = 0
            while cursor < typeIDs.count {
                let typeID = typeIDs[cursor]
                let node: Node
                switch types.kind(of: typeID) {
                case let .typeParam(parameter):
                    node = Node(
                        shape: .typeParameter,
                        symbol: parameter.symbol,
                        reified: symbols.symbol(parameter.symbol)?.flags.contains(.reifiedTypeParameter) == true,
                        edges: []
                    )
                case let .classType(classType):
                    var edges: [Edge] = []
                    for argument in classType.args {
                        switch argument {
                        case let .invariant(type): edges.append(addEdge(.invariant, to: type))
                        case let .out(type): edges.append(addEdge(.out, to: type))
                        case let .in(type): edges.append(addEdge(.in, to: type))
                        case .star: edges.append(Edge(shape: .star, target: nil))
                        }
                    }
                    node = Node(shape: .classType, symbol: nil, reified: false, edges: edges)
                case let .functionType(functionType):
                    var edges: [Edge] = []
                    for type in functionType.contextReceivers { edges.append(addEdge(.contextReceiver, to: type)) }
                    if let receiver = functionType.receiver { edges.append(addEdge(.receiver, to: receiver)) }
                    for type in functionType.params { edges.append(addEdge(.parameter, to: type)) }
                    edges.append(addEdge(.result, to: functionType.returnType))
                    node = Node(shape: .functionType, symbol: nil, reified: false, edges: edges)
                case let .kClassType(kClassType):
                    node = Node(
                        shape: .kClassType,
                        symbol: nil,
                        reified: false,
                        edges: [addEdge(.kClassArgument, to: kClassType.argument)]
                    )
                case let .intersection(members):
                    node = Node(
                        shape: .intersection,
                        symbol: nil,
                        reified: false,
                        edges: members.map { addEdge(.intersectionMember, to: $0) }
                    )
                default:
                    node = Node(shape: .other, symbol: nil, reified: false, edges: [])
                }
                nodes[cursor] = node
                cursor += 1
            }

            let resolvedNodes = nodes
            var input = [UInt64(rootIndices.count), UInt64(resolvedNodes.count)]
            input.append(contentsOf: rootIndices.map(UInt64.init))
            for node in resolvedNodes {
                input.append(node.shape.rawValue)
                input.append(node.symbol.map { UInt64(UInt32(bitPattern: $0.rawValue)) } ?? 0)
                input.append(node.reified ? 1 : 0)
                input.append(UInt64(node.edges.count))
                for edge in node.edges {
                    input.append(edge.shape.rawValue)
                    input.append(edge.target.map { UInt64($0) } ?? .max)
                }
            }
            return (input, resolvedNodes.count)
        }
    }

    static func symbols(in roots: [TypeID], sema: SemaModule) -> [SymbolID] {
        guard !roots.isEmpty else { return [] }
        var builder = GraphBuilder(types: sema.types, symbols: sema.symbols)
        let graph = builder.build(roots)
        guard let symbols = LeanParser.reifiedTypeTokenCapture(
            graph.input,
            outputCapacity: graph.nodeCount
        ) else {
            preconditionFailure("Lean reified type token collection failed")
        }
        return symbols
    }
}
