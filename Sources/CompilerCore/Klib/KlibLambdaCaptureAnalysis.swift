package struct KlibLambdaCaptureAnalysis {
    private struct BodyEdge: Hashable {
        let source: Int32
        let target: Int32
    }

    private let module: KlibIrModule
    private let fileIndex: Int
    private let available: Set<Int>
    private var visitedBodies: Set<Int32> = []
    private var bodyEdges: Set<BodyEdge> = []
    private var referencesByBody: [Int32: Set<Int>] = [:]

    package static func captures(
        of function: KlibFunction, module: KlibIrModule, fileIndex: Int, available: Set<Int>
    ) throws -> [Int] {
        guard let root = function.base.bodyIndex else { return [] }
        var analysis = Self(module: module, fileIndex: fileIndex, available: available)
        try analysis.visitBody(root, from: nil)
        return try analysis.leanCaptures(root: root)
    }

    private func word(_ value: Int32, _ label: String) throws -> UInt64 {
        guard let word = UInt64(exactly: value) else {
            throw KlibFormatError.corruptChunk("negative lambda capture \(label)")
        }
        return word
    }

    private func word(_ value: Int, _ label: String) throws -> UInt64 {
        guard let word = UInt64(exactly: value) else {
            throw KlibFormatError.corruptChunk("negative lambda capture \(label)")
        }
        return word
    }

    private func leanCaptures(root: Int32) throws -> [Int] {
        let sortedEdges = bodyEdges.sorted { left, right in
            if left.source != right.source { return left.source < right.source }
            return left.target < right.target
        }
        let referenceRows: [(body: Int32, signature: Int)] = referencesByBody.keys.sorted().flatMap { body in
            (referencesByBody[body] ?? []).sorted().map { (body: body, signature: $0) }
        }
        let maxBody = max(
            root,
            sortedEdges.map(\.target).max() ?? 0,
            referenceRows.map(\.body).max() ?? 0
        )
        guard maxBody >= 0, maxBody < Int32.max else {
            throw KlibFormatError.corruptChunk("lambda capture body index is out of range")
        }
        let nodeCount = Int(maxBody) + 2
        let sortedAvailable = available.sorted()
        var input: [UInt64] = [
            1,
            try word(root, "root body"),
            try word(nodeCount, "graph node count"),
            try word(sortedEdges.count, "body edge count"),
            try word(referenceRows.count, "reference count"),
            try word(sortedAvailable.count, "available count"),
        ]
        for edge in sortedEdges {
            input.append(try word(edge.source, "body edge source"))
            input.append(try word(edge.target, "body edge target"))
        }
        for reference in referenceRows {
            input.append(try word(reference.body, "reference body"))
            input.append(try word(reference.signature, "reference signature"))
        }
        for signature in sortedAvailable {
            input.append(try word(signature, "available signature"))
        }
        guard let captures = LeanParser.klibLambdaCaptures(input, outputCapacity: sortedAvailable.count) else {
            throw KlibFormatError.corruptChunk("Lean lambda capture analysis unavailable")
        }
        return captures
    }

    private mutating func visitBody(_ index: Int32?, from source: Int32?) throws {
        guard let index else { return }
        if let source { bodyEdges.insert(BodyEdge(source: source, target: index)) }
        guard visitedBodies.insert(index).inserted else { return }
        try visitStatement(module.body(index, fileIndex: fileIndex), body: index)
    }

    private mutating func visitExpressionBody(_ index: Int32?, from source: Int32) throws {
        guard let index else { return }
        bodyEdges.insert(BodyEdge(source: source, target: index))
        guard visitedBodies.insert(index).inserted else { return }
        try visit(module.expressionBody(index, fileIndex: fileIndex), body: index)
    }

    private mutating func visitFunction(_ function: KlibFunctionBase, from source: Int32?) throws {
        try visitBody(function.bodyIndex, from: source)
    }

    private mutating func visitDeclaration(_ declaration: KlibIrDeclaration, body: Int32) throws {
        switch declaration {
        case .variable(let variable): try visitOptional(variable.initializer, body: body)
        case .function(let function): try visitFunction(function.base, from: body)
        case .constructor(let constructor): try visitFunction(constructor.base, from: body)
        case .class(let klass):
            for member in klass.declarations { try visitDeclaration(member, body: body) }
        case .field(let field): try visitExpressionBody(field.initializerIndex, from: body)
        case .anonymousInit(let initializer): try visitBody(initializer.bodyIndex, from: body)
        case .property(let property):
            if let field = property.backingField { try visitExpressionBody(field.initializerIndex, from: body) }
            if let getter = property.getter { try visitFunction(getter.base, from: body) }
            if let setter = property.setter { try visitFunction(setter.base, from: body) }
        case .localDelegatedProperty(let property):
            if let delegate = property.delegate { try visitOptional(delegate.initializer, body: body) }
            if let getter = property.getter { try visitFunction(getter.base, from: body) }
            if let setter = property.setter { try visitFunction(setter.base, from: body) }
        case .enumEntry, .typeParameter, .typeAlias, .valueParameter: break
        }
    }

    private mutating func visitStatement(_ statement: KlibIrStatement, body: Int32) throws {
        switch statement.kind {
        case .expression(let expression): try visit(expression, body: body)
        case .declaration(let declaration): try visitDeclaration(declaration, body: body)
        case .blockBody(let statements): try visitStatements(statements, body: body)
        case .branch(let condition, let result): try visit(condition, body: body); try visit(result, body: body)
        case .catch(let caught): try visit(caught.result, body: body)
        case .syntheticBody: break
        }
    }

    private mutating func visitStatements(_ statements: [KlibIrStatement], body: Int32) throws {
        for statement in statements { try visitStatement(statement, body: body) }
    }

    private mutating func visitOptional(_ expression: KlibIrExpression?, body: Int32) throws {
        if let expression { try visit(expression, body: body) }
    }

    private mutating func visitAccess(_ access: KlibMemberAccess, body: Int32) throws {
        try visitOptional(access.dispatchReceiver, body: body)
        try visitOptional(access.extensionReceiver, body: body)
        for argument in access.arguments { try visit(argument, body: body) }
        for argument in access.argumentsPre240 + access.regularArguments { try visitOptional(argument, body: body) }
    }

    private mutating func record(_ reference: KlibSymbolRef, body: Int32) {
        referencesByBody[body, default: []].insert(reference.signatureIndex)
    }

    private mutating func visit(_ expression: KlibIrExpression, body: Int32) throws {
        switch expression.kind {
        case .getValue(let reference, _): record(reference, body: body)
        case .setValue(let reference, let value, _): record(reference, body: body); try visit(value, body: body)
        case .call(_, let access, _, _), .constructorCall(_, _, let access, _),
             .delegatingConstructorCall(_, let access), .enumConstructorCall(_, let access),
             .functionReference(_, let access, _, _), .propertyReference(_, _, _, _, let access, _):
            try visitAccess(access, body: body)
        case .block(let statements, _), .composite(let statements, _), .when(let statements, _),
             .returnableBlock(_, let statements, _), .inlinedFunctionBlock(_, _, _, let statements, _, _, _):
            try visitStatements(statements, body: body)
        case .return(_, let value), .throw(let value), .getClass(let value), .typeOp(_, _, let value):
            try visit(value, body: body)
        case .getField(let access, _): try visitOptional(access.receiver, body: body)
        case .setField(let access, let value, _): try visitOptional(access.receiver, body: body); try visit(value, body: body)
        case .while(let loop), .doWhile(let loop):
            try visit(loop.condition, body: body); try visitOptional(loop.body, body: body)
        case .stringConcat(let values):
            for value in values { try visit(value, body: body) }
        case .try(let result, let catches, let finally):
            try visit(result, body: body); try visitStatements(catches, body: body); try visitOptional(finally, body: body)
        case .vararg(_, let elements):
            for element in elements {
                switch element {
                case .expression(let value), .spread(let value, _, _): try visit(value, body: body)
                }
            }
        case .functionExpression(let function, _): try visitFunction(function.base, from: body)
        case .richFunctionReference(let values, _, _, let function, _, _):
            for value in values { try visit(value, body: body) }
            try visitFunction(function.base, from: body)
        case .richPropertyReference(let values, _, let getter, let setter, _):
            for value in values { try visit(value, body: body) }
            try visitFunction(getter.base, from: body)
            if let setter { try visitFunction(setter.base, from: body) }
        case .dynamicMember(_, let receiver): try visit(receiver, body: body)
        case .dynamicOperator(_, let receiver, let arguments):
            try visit(receiver, body: body)
            for argument in arguments { try visit(argument, body: body) }
        case .errorCallExpression(_, let receiver, let arguments):
            try visitOptional(receiver, body: body)
            for argument in arguments { try visit(argument, body: body) }
        case .constNull, .constBool, .constChar, .constByte, .constShort, .constInt, .constLong,
             .constFloat, .constDouble, .constString, .getObject, .getEnumValue, .classReference,
             .break, .continue, .instanceInitializerCall, .localDelegatedPropertyReference,
             .errorExpression, .missingExpression:
            break
        }
    }
}
