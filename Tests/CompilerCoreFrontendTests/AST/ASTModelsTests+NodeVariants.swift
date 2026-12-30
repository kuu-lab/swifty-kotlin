#if canImport(Testing)
@testable import CompilerCore
import Testing
import Foundation
@testable import CompilerTestSupport

extension ASTModelsTests {

    @Test
    func pathScopedExpressionSearchPreservesSelectionOrder() {
        let context = makeCompilationContext(inputs: [], includeStdlib: false)
        let sourceManager = context.sourceManager
        let firstPath = "first/café.kt"
        let equivalentPath = "first/cafe\u{301}.kt"
        let firstFile = sourceManager.addFile(path: firstPath, contents: Data("1".utf8))
        let secondFile = sourceManager.addFile(path: "second/café.kt", contents: Data("2".utf8))
        let emptyFile = sourceManager.addFile(path: "", contents: Data())
        // Updating contents under a canonically equivalent path retains
        // the same FileID; both spellings still select that file.
        #expect(sourceManager.addFile(path: equivalentPath, contents: Data("changed".utf8)) == firstFile)

        let arena = ASTArena()
        let fileOrder: [FileID] = [secondFile, firstFile, .invalid, firstFile, emptyFile, secondFile,
                                   FileID(rawValue: 999), firstFile]
        let ids = fileOrder.enumerated().map { index, file in
            let range = SourceRange(
                start: SourceLocation(file: file, offset: index),
                end: SourceLocation(file: file, offset: index + 1)
            )
            return arena.appendExpr(.intLiteral(Int64(index), range))
        }
        let ast = ASTModule(files: [], arena: arena, declarationCount: 0, tokenCount: 0)
        for path in [firstPath, equivalentPath, "second/café.kt", "absent.kt", ""] {
            let eligible = zip(ids, fileOrder).compactMap { id, file in
                sourceManager.path(of: file) == path ? id : nil
            }
            // Reject the first eligible expression, then accept the rest.
            let expected = Array(eligible.dropFirst())
            var allVisited: [ExprID] = []
            let all = allExprIDs(in: ast, path: path, ctx: context) { id, expression in
                allVisited.append(id)
                #expect(expression == arena.expr(id))
                return id != eligible.first
            }
            #expect(all == expected)
            #expect(allVisited == eligible)
            var firstVisited: [ExprID] = []
            let first = firstExprID(in: ast, path: path, ctx: context) { id, expression in
                firstVisited.append(id)
                #expect(expression == arena.expr(id))
                return id != eligible.first
            }
            #expect(first == expected.first)
            #expect(firstVisited == Array(eligible.prefix(2)))
        }
    }

    @Test
    func testConstructorDeclAndDelegationCallInitializers() {
        let interner = StringInterner()
        let range = makeRange(start: 10, end: 50)
        let typeRef = TypeRefID(rawValue: 0)

        let delegationThis = ConstructorDelegationCall(
            kind: .this,
            args: [CallArgument(label: nil, expr: ExprID(rawValue: 0))],
            range: range
        )
        #expect(delegationThis.kind == .this)
        #expect(delegationThis.args.count == 1)
        #expect(delegationThis.range == range)

        let delegationSuper = ConstructorDelegationCall(
            kind: .super_,
            args: [],
            range: range
        )
        #expect(delegationSuper.kind == .super_)
        #expect(delegationSuper.args.isEmpty)
        #expect(delegationThis != delegationSuper)

        let ctorDefault = ConstructorDecl(range: range)
        #expect(ctorDefault.range == range)
        #expect(ctorDefault.modifiers == [])
        #expect(ctorDefault.valueParams.isEmpty)
        #expect(ctorDefault.delegationCall == nil)
        #expect(ctorDefault.body == .unit)

        let param = ValueParamDecl(name: interner.intern("x"), type: typeRef)
        let ctorFull = ConstructorDecl(
            range: range,
            modifiers: [.public],
            valueParams: [param],
            delegationCall: delegationThis,
            body: .block([ExprID(rawValue: 1)], range)
        )
        #expect(ctorFull.modifiers == [.public])
        #expect(ctorFull.valueParams.count == 1)
        #expect(ctorFull.delegationCall != nil)
        if case let .block(exprs, _) = ctorFull.body {
            #expect(exprs.count == 1)
        } else {
            Issue.record("Expected .block body")
        }

        let classDeclWithCtor = ClassDecl(
            range: range,
            name: interner.intern("Foo"),
            modifiers: [],
            typeParams: [],
            primaryConstructorParams: [],
            secondaryConstructors: [ctorFull]
        )
        #expect(classDeclWithCtor.secondaryConstructors.count == 1)
        #expect(classDeclWithCtor.initBlocks.isEmpty)
    }
}

extension ASTModelsTests {
    @Test
    func testAllDeclVariantsInArena() {
        let interner = StringInterner()
        let r = makeRange(start: 0, end: 5)
        let arena = ASTArena()

        let classID = arena.appendDecl(.classDecl(ClassDecl(range: r, name: interner.intern("MyClass"), modifiers: [.public], typeParams: [], primaryConstructorParams: [])))
        let ifaceID = arena.appendDecl(.interfaceDecl(InterfaceDecl(range: r, name: interner.intern("MyInterface"), modifiers: [.abstract])))
        let funID = arena.appendDecl(.funDecl(FunDecl(range: r, name: interner.intern("doStuff"), modifiers: [.suspend])))
        let propID = arena.appendDecl(.propertyDecl(PropertyDecl(range: r, name: interner.intern("count"), modifiers: [.private], type: TypeRefID(rawValue: 0))))
        let aliasID = arena.appendDecl(.typeAliasDecl(TypeAliasDecl(range: r, name: interner.intern("StringList"), modifiers: [.internal])))
        let objID = arena.appendDecl(.objectDecl(ObjectDecl(range: r, name: interner.intern("Companion"), modifiers: [.public])))
        let enumID = arena.appendDecl(.enumEntryDecl(EnumEntryDecl(range: r, name: interner.intern("RED"))))

        #expect(arena.declarations().count == 7)

        if case let .classDecl(decl) = arena.decl(classID) {
            #expect(decl.name == interner.intern("MyClass"))
        } else {
            Issue.record("Expected classDecl")
        }
        if case let .interfaceDecl(decl) = arena.decl(ifaceID) {
            #expect(decl.name == interner.intern("MyInterface"))
            #expect(decl.modifiers == [.abstract])
        } else {
            Issue.record("Expected interfaceDecl")
        }
        if case let .funDecl(decl) = arena.decl(funID) {
            #expect(decl.name == interner.intern("doStuff"))
            #expect(decl.modifiers == [.suspend])
        } else {
            Issue.record("Expected funDecl")
        }
        if case let .propertyDecl(decl) = arena.decl(propID) {
            #expect(decl.name == interner.intern("count"))
            #expect(decl.modifiers == [.private])
        } else {
            Issue.record("Expected propertyDecl")
        }
        if case let .typeAliasDecl(decl) = arena.decl(aliasID) {
            #expect(decl.name == interner.intern("StringList"))
            #expect(decl.modifiers == [.internal])
        } else {
            Issue.record("Expected typeAliasDecl")
        }
        if case let .objectDecl(decl) = arena.decl(objID) {
            #expect(decl.name == interner.intern("Companion"))
        } else {
            Issue.record("Expected objectDecl")
        }
        if case let .enumEntryDecl(decl) = arena.decl(enumID) {
            #expect(decl.name == interner.intern("RED"))
        } else {
            Issue.record("Expected enumEntryDecl")
        }
    }

    @Test
    func testTypeRefNamedVariant() {
        let interner = StringInterner()
        let arena = ASTArena()
        let id = arena.appendTypeRef(.named(path: [interner.intern("kotlin"), interner.intern("String")], args: [], nullable: false))
        if case let .named(path, args, nullable) = arena.typeRef(id) {
            #expect(path.count == 2)
            #expect(args.isEmpty)
            #expect(!(nullable))
        } else {
            Issue.record("Expected .named")
        }
    }

    @Test
    func testTypeRefNamedNullableVariant() {
        let interner = StringInterner()
        let arena = ASTArena()
        let id = arena.appendTypeRef(.named(path: [interner.intern("Int")], args: [], nullable: true))
        if case let .named(_, _, nullable) = arena.typeRef(id) {
            #expect(nullable)
        } else {
            Issue.record("Expected .named")
        }
    }

    @Test
    func testTypeRefNamedWithTypeArgs() {
        let interner = StringInterner()
        let arena = ASTArena()
        let innerID = arena.appendTypeRef(.named(path: [interner.intern("String")], args: [], nullable: false))
        let id = arena.appendTypeRef(.named(
            path: [interner.intern("List")],
            args: [.invariant(innerID)],
            nullable: false
        ))
        if case let .named(path, args, _) = arena.typeRef(id) {
            #expect(path.count == 1)
            #expect(args.count == 1)
        } else {
            Issue.record("Expected .named")
        }
    }

    @Test
    func testTypeRefFunctionTypeVariant() {
        let arena = ASTArena()
        let paramID = arena.appendTypeRef(.named(path: [], args: [], nullable: false))
        let returnID = arena.appendTypeRef(.named(path: [], args: [], nullable: false))
        let id = arena.appendTypeRef(.functionType(contextReceivers: [], receiver: nil, params: [paramID], returnType: returnID, isSuspend: false, nullable: false))
        if case let .functionType(contextReceivers, _, params, ret, isSuspend, nullable) = arena.typeRef(id) {
            #expect(contextReceivers.isEmpty)
            #expect(params.count == 1)
            #expect(ret == returnID)
            #expect(!(isSuspend))
            #expect(!(nullable))
        } else {
            Issue.record("Expected .functionType")
        }
    }

    @Test
    func testTypeRefFunctionTypeSuspendNullable() {
        let arena = ASTArena()
        let returnID = arena.appendTypeRef(.named(path: [], args: [], nullable: false))
        let id = arena.appendTypeRef(.functionType(contextReceivers: [], receiver: nil, params: [], returnType: returnID, isSuspend: true, nullable: true))
        if case let .functionType(contextReceivers, _, params, _, isSuspend, nullable) = arena.typeRef(id) {
            #expect(contextReceivers.isEmpty)
            #expect(params.isEmpty)
            #expect(isSuspend)
            #expect(nullable)
        } else {
            Issue.record("Expected .functionType")
        }
    }

    @Test
    func testTypeRefEquality() {
        let interner = StringInterner()
        let a = TypeRef.named(path: [interner.intern("Int")], args: [], nullable: false)
        let b = TypeRef.named(path: [interner.intern("Int")], args: [], nullable: false)
        let c = TypeRef.named(path: [interner.intern("Int")], args: [], nullable: true)
        #expect(a == b)
        #expect(a != c)
    }

    @Test
    func testTypeArgRefAllVariants() {
        let typeRef = TypeRefID(rawValue: 5)
        let invariant = TypeArgRef.invariant(typeRef)
        let outArg = TypeArgRef.out(typeRef)
        let inArg = TypeArgRef.in(typeRef)
        let star = TypeArgRef.star

        #expect(invariant != outArg)
        #expect(invariant != inArg)
        #expect(invariant != star)
        #expect(outArg != inArg)
        #expect(outArg != star)
        #expect(inArg != star)

        #expect(TypeArgRef.invariant(typeRef) == invariant)
        #expect(TypeArgRef.out(typeRef) == outArg)
        #expect(TypeArgRef.in(typeRef) == inArg)
        #expect(TypeArgRef.star == star)
    }
}

extension ASTModelsTests {

    @Test
    func testASTArenaExprLookup() {
        let r = makeRange(start: 0, end: 5)
        let arena = ASTArena()
        let id0 = arena.appendExpr(.intLiteral(42, r))
        let id1 = arena.appendExpr(.boolLiteral(true, r))

        if case let .intLiteral(val, _) = arena.expr(id0) {
            #expect(val == 42)
        } else {
            Issue.record("Expected .intLiteral from arena.expr()")
        }

        if case let .boolLiteral(val, _) = arena.expr(id1) {
            #expect(val)
        } else {
            Issue.record("Expected .boolLiteral from arena.expr()")
        }
    }

    @Test
    func testASTArenaExprReturnsNilForInvalidID() {
        let arena = ASTArena()
        #expect(arena.expr(ExprID(rawValue: -1)) == nil)
        #expect(arena.expr(ExprID(rawValue: 0)) == nil)
        #expect(arena.expr(ExprID(rawValue: 999)) == nil)
    }

    @Test
    func testASTArenaExprSequentialIDs() {
        let r = makeRange(start: 0, end: 5)
        let arena = ASTArena()
        let id0 = arena.appendExpr(.intLiteral(1, r))
        let id1 = arena.appendExpr(.intLiteral(2, r))
        let id2 = arena.appendExpr(.intLiteral(3, r))
        #expect(id0.rawValue == 0)
        #expect(id1.rawValue == 1)
        #expect(id2.rawValue == 2)
    }

    @Test
    func testASTArenaIndexesCallArgumentParentsAndTracksAppends() {
        let interner = StringInterner()
        let range = makeRange(start: 0, end: 1)
        let arena = ASTArena()
        let body = arena.appendExpr(.intLiteral(1, range))
        let lambda = arena.appendExpr(.lambdaLiteral(params: [], body: body, range: range))
        let otherArgument = arena.appendExpr(.intLiteral(2, range))
        let callee = arena.appendExpr(.nameRef(interner.intern("consume"), range))
        let topLevelCall = arena.appendExpr(.call(
            callee: callee,
            typeArgs: [],
            args: [
                CallArgument(expr: otherArgument),
                CallArgument(expr: lambda),
                CallArgument(expr: lambda)
            ],
            range: range
        ))
        let receiver = arena.appendExpr(.nameRef(interner.intern("receiver"), range))
        let memberCall = arena.appendExpr(.memberCall(
            receiver: receiver,
            callee: interner.intern("consume"),
            typeArgs: [],
            args: [CallArgument(expr: lambda)],
            range: range
        ))
        let safeMemberCall = arena.appendExpr(.safeMemberCall(
            receiver: receiver,
            callee: interner.intern("consume"),
            typeArgs: [],
            args: [CallArgument(expr: lambda)],
            range: range
        ))

        let initialParents = [
            ASTCallArgumentParent(callExprID: topLevelCall, argumentIndex: 1),
            ASTCallArgumentParent(callExprID: memberCall, argumentIndex: 0),
            ASTCallArgumentParent(callExprID: safeMemberCall, argumentIndex: 0)
        ]
        #expect(arena.callArgumentParents(of: lambda) == initialParents)

        let appendedCall = arena.appendExpr(.memberCall(
            receiver: receiver,
            callee: interner.intern("consume"),
            typeArgs: [],
            args: [CallArgument(expr: lambda)],
            range: range
        ))
        let existingParents = initialParents + [ASTCallArgumentParent(callExprID: appendedCall, argumentIndex: 0)]
        #expect(arena.callArgumentParents(of: lambda) == existingParents)

        let worker = ASTArena()
        let workerArgument = worker.appendExpr(.intLiteral(3, range))
        let workerOther = worker.appendExpr(.intLiteral(4, range))
        let firstWorkerCall = worker.appendExpr(.call(
            callee: workerOther, typeArgs: [],
            args: [CallArgument(expr: workerOther), CallArgument(expr: workerArgument), CallArgument(expr: workerArgument)],
            range: range
        ))
        let secondWorkerCall = worker.appendExpr(.call(
            callee: workerOther, typeArgs: [], args: [CallArgument(expr: workerArgument)], range: range
        ))
        let remap = arena.appendFileSnapshot(worker.snapshot(), sharedStringCount: 0, addedStrings: [])
        let mergedArgument = remap.remap(workerArgument)
        let mergedParents = [
            ASTCallArgumentParent(callExprID: remap.remap(firstWorkerCall), argumentIndex: 1),
            ASTCallArgumentParent(callExprID: remap.remap(secondWorkerCall), argumentIndex: 0),
        ]
        #expect(arena.callArgumentParents(of: mergedArgument) == mergedParents)
        #expect(arena.callArgumentParents(of: lambda) == existingParents)
        let afterMerge = arena.appendExpr(.call(
            callee: callee, typeArgs: [], args: [CallArgument(expr: mergedArgument)], range: range
        ))
        #expect(arena.callArgumentParents(of: mergedArgument) == mergedParents + [
            ASTCallArgumentParent(callExprID: afterMerge, argumentIndex: 0)
        ])
        #expect(arena.callArgumentParents(of: lambda) == existingParents)
    }

    @Test
    func testASTArenaExprWithMultipleTypes() {
        let interner = StringInterner()
        let r = makeRange(start: 0, end: 10)
        let arena = ASTArena()
        let intID = arena.appendExpr(.intLiteral(1, r))
        let boolID = arena.appendExpr(.boolLiteral(false, r))
        let strID = arena.appendExpr(.stringLiteral(interner.intern("test"), r))
        let breakID = arena.appendExpr(.breakExpr(range: r))

        if case .intLiteral = arena.expr(intID) {} else { Issue.record("Expected .intLiteral") }
        if case .boolLiteral = arena.expr(boolID) {} else { Issue.record("Expected .boolLiteral") }
        if case .stringLiteral = arena.expr(strID) {} else { Issue.record("Expected .stringLiteral") }
        if case .breakExpr = arena.expr(breakID) {} else { Issue.record("Expected .breakExpr") }
    }
}
#endif
