public struct ASTNodeID: RawInt32ID {
    public let rawValue: Int32

    public static let invalid = ASTNodeID(rawValue: -1)

    public init(rawValue: Int32 = -1) {
        self.rawValue = rawValue
    }
}

public struct ExprID: RawInt32ID {
    public let rawValue: Int32

    public static let invalid = ExprID(rawValue: -1)

    public init(rawValue: Int32 = -1) {
        self.rawValue = rawValue
    }
}

public struct TypeRefID: RawInt32ID {
    public let rawValue: Int32

    public static let invalid = TypeRefID(rawValue: -1)

    public init(rawValue: Int32 = -1) {
        self.rawValue = rawValue
    }
}

public enum Visibility: Int, Sendable, Codable {
    case `public`
    case `private`
    case `internal`
    case protected
}

public struct Modifiers: OptionSet, Sendable, Codable, Hashable {
    public let rawValue: Int32

    public init(rawValue: Int32) {
        self.rawValue = rawValue
    }

    public static let `public` = Modifiers(rawValue: Int32(1) << 0)
    public static let `internal` = Modifiers(rawValue: Int32(1) << 1)
    public static let `private` = Modifiers(rawValue: Int32(1) << 2)
    public static let protected = Modifiers(rawValue: Int32(1) << 3)
    public static let final = Modifiers(rawValue: Int32(1) << 4)
    public static let open = Modifiers(rawValue: Int32(1) << 5)
    public static let abstract = Modifiers(rawValue: Int32(1) << 6)
    public static let sealed = Modifiers(rawValue: Int32(1) << 7)
    public static let data = Modifiers(rawValue: Int32(1) << 8)
    public static let annotationClass = Modifiers(rawValue: Int32(1) << 9)
    public static let inline = Modifiers(rawValue: Int32(1) << 10)
    public static let suspend = Modifiers(rawValue: Int32(1) << 11)
    public static let tailrec = Modifiers(rawValue: Int32(1) << 12)
    public static let `operator` = Modifiers(rawValue: Int32(1) << 13)
    public static let infix = Modifiers(rawValue: Int32(1) << 14)
    public static let crossinline = Modifiers(rawValue: Int32(1) << 15)
    public static let noinline = Modifiers(rawValue: Int32(1) << 16)
    public static let vararg = Modifiers(rawValue: Int32(1) << 17)
    public static let external = Modifiers(rawValue: Int32(1) << 18)
    public static let expect = Modifiers(rawValue: Int32(1) << 19)
    public static let actual = Modifiers(rawValue: Int32(1) << 20)
    public static let value = Modifiers(rawValue: Int32(1) << 21)
    public static let enumModifier = Modifiers(rawValue: Int32(1) << 22)
    public static let inner = Modifiers(rawValue: Int32(1) << 23)
    public static let companion = Modifiers(rawValue: Int32(1) << 24)
    public static let const = Modifiers(rawValue: Int32(1) << 25)
    public static let override = Modifiers(rawValue: Int32(1) << 26)
    public static let funModifier = Modifiers(rawValue: Int32(1) << 27)
    public static let lateinit = Modifiers(rawValue: Int32(1) << 28)
}

public enum Decl: Codable {
    case classDecl(ClassDecl)
    case interfaceDecl(InterfaceDecl)
    case funDecl(FunDecl)
    case propertyDecl(PropertyDecl)
    case typeAliasDecl(TypeAliasDecl)
    case objectDecl(ObjectDecl)
    case enumEntryDecl(EnumEntryDecl)
}

public extension Visibility {
    init(modifiers: Modifiers) {
        self = LeanDeclarationVisibility.modifierPlan(modifiers).effectiveVisibility
    }
}

public extension Decl {
    var annotations: [AnnotationNode] {
        switch self {
        case let .classDecl(decl): decl.annotations
        case let .interfaceDecl(decl): decl.annotations
        case let .objectDecl(decl): decl.annotations
        case let .funDecl(decl): decl.annotations
        case let .propertyDecl(decl): decl.annotations
        case let .typeAliasDecl(decl): decl.annotations
        case let .enumEntryDecl(decl): decl.annotations
        }
    }

    var range: SourceRange {
        switch self {
        case let .classDecl(decl): decl.range
        case let .interfaceDecl(decl): decl.range
        case let .objectDecl(decl): decl.range
        case let .funDecl(decl): decl.range
        case let .propertyDecl(decl): decl.range
        case let .typeAliasDecl(decl): decl.range
        case let .enumEntryDecl(decl): decl.range
        }
    }
}

extension Decl {
    var name: InternedString {
        switch self {
        case let .classDecl(decl): decl.name
        case let .interfaceDecl(decl): decl.name
        case let .objectDecl(decl): decl.name
        case let .funDecl(decl): decl.name
        case let .propertyDecl(decl): decl.name
        case let .typeAliasDecl(decl): decl.name
        case let .enumEntryDecl(decl): decl.name
        }
    }

    /// Visits nominal members in declaration-group order, without building a combined array.
    func forEachNominalMember(_ visit: (DeclID) -> Void) {
        func visitMembers(
            _ functions: [DeclID], _ properties: [DeclID],
            _ classes: [DeclID], _ objects: [DeclID], companion: DeclID? = nil
        ) {
            functions.forEach(visit)
            properties.forEach(visit)
            classes.forEach(visit)
            objects.forEach(visit)
            if let companion { visit(companion) }
        }

        switch self {
        case let .classDecl(decl):
            visitMembers(decl.memberFunctions, decl.memberProperties, decl.nestedClasses, decl.nestedObjects,
                         companion: decl.companionObject)
        case let .interfaceDecl(decl):
            visitMembers(decl.memberFunctions, decl.memberProperties, decl.nestedClasses, decl.nestedObjects,
                         companion: decl.companionObject)
        case let .objectDecl(decl):
            visitMembers(decl.memberFunctions, decl.memberProperties, decl.nestedClasses, decl.nestedObjects)
        default:
            break
        }
    }

    var nestedNominalDecls: [DeclID] {
        switch self {
        case let .classDecl(classDecl):
            classDecl.nestedClasses + classDecl.nestedObjects + (classDecl.companionObject.map { [$0] } ?? [])
        case let .interfaceDecl(interfaceDecl):
            interfaceDecl.nestedClasses + interfaceDecl.nestedObjects + (interfaceDecl.companionObject.map { [$0] } ?? [])
        case let .objectDecl(objectDecl):
            objectDecl.nestedClasses + objectDecl.nestedObjects
        default:
            []
        }
    }
}
