#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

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
#endif
