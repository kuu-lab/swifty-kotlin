@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct OverrideModifierInheritanceTests {
    @Test(arguments: [false, true], [false, true])
    func diamondInheritsBothModifiers(reverseDeclarations: Bool, reverseSupertypes: Bool) throws {
        let supertypes = reverseSupertypes ? "Right, Left" : "Left, Right"
        var declarations = [
            "class Leaf : \(supertypes) { override fun plus(n: Int): Int = n }",
            "interface Left : Base { override fun plus(n: Int): Int }",
            "interface Right : Base { override fun plus(n: Int): Int }",
            "interface Base { infix operator fun plus(n: Int): Int }",
        ]
        if reverseDeclarations { declarations.reverse() }
        declarations.append("fun probe(x: Leaf): Int = (x plus 1) + (x + 2)")
        let ctx = try semaContext(from: declarations.joined(separator: "\n"), includeStdlib: false)
        let symbols = try #require(ctx.sema?.symbols)
        for owner in ["Left", "Right", "Leaf"] {
            let name = [owner, "plus"].map { ctx.interner.intern($0) }
            let member = try #require(symbols.lookupAll(fqName: name).first)
            #expect(symbols.symbol(member)?.flags.contains(Self.modifiers) == true)
        }
    }

    @Test
    func onlyTheCycleWithASeedInherits() {
        let graph = MemberGraph()
        let downstream = graph.add("Downstream")
        let first = graph.add("First")
        let second = graph.add("Second")
        let unrelated = graph.add("Unrelated")
        let unrelatedBase = graph.add("UnrelatedBase")
        let seed = graph.add("Seed", flags: Self.modifiers)
        graph.setBases([first], of: downstream)
        graph.setBases([second], of: first)
        graph.setBases([first, seed], of: second)
        graph.setBases([unrelatedBase], of: unrelated)
        graph.setBases([unrelated], of: unrelatedBase)

        graph.inheritModifiers()

        for member in [first, second, downstream] {
            #expect(graph.modifiers(of: member) == Self.modifiers)
        }
        for member in [unrelated, unrelatedBase] {
            #expect(graph.modifiers(of: member).isEmpty)
        }
    }

    @Test
    func preservesImportedAndBundledPropagationBoundaries() {
        let graph = MemberGraph()
        let seed = graph.add("Seed", origin: nil, flags: [.importedLibrary, Self.modifiers])
        let direct = graph.add("Direct")
        let imported = graph.add("Imported", origin: nil, flags: [.importedLibrary, .overrideMember])
        let belowImported = graph.add("BelowImported")
        graph.setBases([seed], of: direct)
        graph.setBases([seed], of: imported)
        graph.setBases([imported], of: belowImported)

        let bundled = graph.add("Bundled", origin: .bundledStdlib)
        let residual = graph.add("Residual", origin: .residualStdlib)
        let withoutSite = graph.add("WithoutSite", origin: nil)
        let belowBundled = graph.add("BelowBundled")
        for member in [bundled, residual, withoutSite] {
            graph.setBases([seed], of: member)
        }
        graph.setBases([bundled], of: belowBundled)

        graph.inheritModifiers()

        #expect(graph.modifiers(of: direct) == Self.modifiers)
        #expect(graph.modifiers(of: imported).isEmpty)
        #expect(graph.modifiers(of: belowImported).isEmpty)
        for member in [bundled, residual, withoutSite, belowBundled] {
            #expect(graph.modifiers(of: member) == .infixFunction)
        }
    }

    private static let modifiers: SymbolFlags = [.infixFunction, .operatorFunction]

    private struct MemberGraph {
        struct Member {
            let owner: SymbolID
            let function: SymbolID
        }

        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        let sources = SourceManager()

        func add(_ owner: String, origin: SourceOrigin? = .user, flags: SymbolFlags = .overrideMember) -> Member {
            let ownerName = interner.intern(owner)
            let functionName = interner.intern("plus")
            let site = origin.map {
                let file = sources.addFile(path: owner + ".kt", contents: Data(), origin: $0)
                let location = SourceLocation(file: file, offset: 0)
                return SourceRange(start: location, end: location)
            }
            let ownerID = symbols.define(kind: .interface, name: ownerName, fqName: [ownerName],
                                         declSite: site, visibility: .public)
            let functionID = symbols.define(kind: .function, name: functionName, fqName: [ownerName, functionName],
                                            declSite: site, visibility: .public, flags: flags)
            symbols.setParentSymbol(ownerID, for: functionID)
            symbols.setFunctionSignature(FunctionSignature(parameterTypes: [types.intType], returnType: types.intType),
                                         for: functionID)
            return Member(owner: ownerID, function: functionID)
        }

        func setBases(_ bases: [Member], of member: Member) {
            symbols.setDirectSupertypes(bases.map(\.owner), for: member.owner)
        }

        func inheritModifiers() {
            let phase = DataFlowSemaPhase()
            phase.inheritOperatorModifierForOverrides(symbols: symbols, types: types, sourceManager: sources)
            phase.inheritInfixModifierForOverrides(symbols: symbols, types: types)
        }

        func modifiers(of member: Member) -> SymbolFlags {
            (symbols.symbol(member.function)?.flags ?? []).intersection(OverrideModifierInheritanceTests.modifiers)
        }
    }
}
