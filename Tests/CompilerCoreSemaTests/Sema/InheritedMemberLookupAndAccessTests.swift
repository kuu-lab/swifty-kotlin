@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import Foundation

@Suite
struct ExplicitInheritedMemberLookupTests {
    @Test
    func covariantAbstractInterfaceReturnsWinBeforeInheritanceDistance() throws {
        let ctx = makeContextFromSource("""
        interface Wide<T>
        interface Narrow<T> : Wide<T>
        interface Root<T> { fun value(): Wide<T> }
        interface Broad<T> : Root<T> { override fun value(): Wide<T> }
        interface Deep<T> : Root<T> { override fun value(): Narrow<T> }
        interface Through<T> : Deep<T>
        interface Combined<T> : Broad<T>, Through<T>
        interface Reverse<T> : Through<T>, Broad<T>
        interface SameDepth<T> : Broad<T>, Deep<T>
        interface Implicit<T> : Combined<T> { fun read(): Narrow<T> = value() }
        class Implementation<T>(private val result: Narrow<T>) : Combined<T> {
            override fun value(): Narrow<T> = result
        }
        fun <T> probe(receiver: Combined<T>): Narrow<T> = receiver.value()
        fun <T> reverse(receiver: Reverse<T>): Narrow<T> = receiver.value()
        fun <T> sameDepth(receiver: SameDepth<T>): Narrow<T> = receiver.value()
        fun <T> safe(receiver: Combined<T>?): Narrow<T>? = receiver?.value()
        fun <T> own(receiver: Implementation<T>): Narrow<T> = receiver.value()

        interface Equal<T> : Root<T> { override fun value(): Wide<T> }
        interface EqualThrough<T> : Equal<T>
        interface EqualCombined<T> : Broad<T>, EqualThrough<T>
        fun <T> unchanged(receiver: EqualCombined<T>): Wide<T> = receiver.value()

        interface GenericRoot { fun <T> choose(value: T): Wide<T> }
        interface GenericBroad : GenericRoot { override fun <A> choose(value: A): Wide<A> }
        interface GenericDeep : GenericRoot { override fun <B> choose(value: B): Narrow<B> }
        interface GenericThrough : GenericDeep
        interface GenericCombined : GenericBroad, GenericThrough
        fun <T> generic(receiver: GenericCombined, value: T): Narrow<T> = receiver.choose(value)

        open class Concrete<T>(private val result: Narrow<T>) : Deep<T> {
            override fun value(): Narrow<T> = result
        }
        class ConcreteChild<T>(result: Narrow<T>) : Concrete<T>(result), Broad<T>
        fun <T> concrete(receiver: ConcreteChild<T>): Narrow<T> = receiver.value()
        interface DefaultRoot<T> { fun defaultValue(value: Narrow<T>): Wide<T> }
        interface DefaultNarrow<T> : DefaultRoot<T> {
            override fun defaultValue(value: Narrow<T>): Narrow<T> = value
        }
        interface DefaultThrough<T> : DefaultRoot<T>
        interface DefaultCombined<T> : DefaultThrough<T>, DefaultNarrow<T>
        fun <T> useDefault(receiver: DefaultCombined<T>, value: Narrow<T>): Narrow<T> = receiver.defaultValue(value)
        """, includeStdlib: false)
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.errorDiagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let names = ["Deep", "Implementation", "Broad", "GenericDeep", "Concrete", "DefaultNarrow"]
        let ownerCounts = Dictionary(grouping: sema.bindings.callBindings.values.compactMap { binding -> String? in
            guard let declaration = sema.symbols.symbol(binding.chosenCallee),
                  ["value", "choose", "defaultValue"].contains(ctx.interner.resolve(declaration.name)),
                  let owner = sema.symbols.parentSymbol(for: binding.chosenCallee),
                  let ownerInfo = sema.symbols.symbol(owner) else { return nil }
            let name = ctx.interner.resolve(ownerInfo.name)
            return names.contains(name) ? name : nil
        }, by: { $0 }).mapValues(\.count)
        #expect(ownerCounts == ["Deep": 5, "Implementation": 1, "Broad": 1, "GenericDeep": 1, "Concrete": 1, "DefaultNarrow": 1])
        #expect(memberCallExprIDs(named: "value", in: ast, interner: ctx.interner).count >= 5)
    }

    @Test
    func incompatibleAbstractReturnsRemainDistinctCandidates() {
        let (sema, symbols, types, interner) = makeSemaModule()
        func interface(_ name: String) -> SymbolID {
            let interned = interner.intern(name)
            return symbols.define(kind: .interface, name: interned, fqName: [interned], declSite: nil, visibility: .public)
        }
        func type(_ owner: SymbolID) -> TypeID {
            types.make(.classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull)))
        }
        let left = interface("Left")
        let right = interface("Right")
        let combined = interface("Combined")
        symbols.setDirectSupertypes([left, right], for: combined)
        types.setNominalDirectSupertypes([left, right], for: combined)
        let name = interner.intern("conflict")
        func member(_ owner: SymbolID, returnType: TypeID) -> SymbolID {
            let symbol = symbols.define(
                kind: .function, name: name, fqName: (symbols.symbol(owner)?.fqName ?? []) + [name],
                declSite: nil, visibility: .public, flags: [.abstractType]
            )
            symbols.setParentSymbol(owner, for: symbol)
            symbols.setFunctionSignature(FunctionSignature(receiverType: type(owner), parameterTypes: [], returnType: returnType), for: symbol)
            return symbol
        }
        let intMember = member(left, returnType: types.intType)
        let stringMember = member(right, returnType: types.stringType)
        let candidates = TypeCheckHelpers().collectMemberFunctionCandidates(
            named: name, receiverType: type(combined), sema: sema, interner: interner
        )
        #expect(Set(candidates) == [intMember, stringMember])
    }

    @Test
    func inheritedOwnersKeepNearestOverrideAndSameArityOverload() throws {
        let ctx = makeContextFromSource("""
        interface Root {
            fun choose(value: String): String
            fun choose(value: Int): Int
        }
        interface Left : Root
        interface Right : Root
        open class Base : Left, Right {
            override fun choose(value: String): String = value
            override fun choose(value: Int): Int = value
            private fun hidden(): Int = 0
        }
        class Child : Base() {
            override fun choose(value: String): String = value
        }
        fun readText(receiver: Child): String = receiver.choose("text")
        fun readNumber(receiver: Child): Int = receiver.choose(4)
        """, includeStdlib: false)
        try runSema(ctx)

        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let child = try #require(ctx.symbol("Child"))
        let base = try #require(ctx.symbol("Base"))
        let root = try #require(ctx.symbol("Root"))
        let receiver = sema.types.make(.classType(ClassType(classSymbol: child, args: [], nullability: .nonNull)))
        let helpers = TypeCheckHelpers()
        let name = ctx.interner.intern("choose")

        let visible = helpers.collectMemberFunctionCandidates(
            named: name, receiverType: receiver, sema: sema, interner: ctx.interner
        )
        #expect(visible.count == 2)
        #expect(visible.map { sema.symbols.parentSymbol(for: $0) } == [child, base])
        #expect(visible.map { sema.symbols.functionSignature(for: $0)?.parameterTypes } == [
            [sema.types.stringType], [sema.types.intType],
        ])
        // Filtering intermediate owners must still traverse the diamond.
        let onlyRoot = helpers.collectMemberFunctionCandidates(
            named: name, receiverType: receiver, sema: sema, allowedOwnerSymbols: [root], interner: ctx.interner
        )
        #expect(onlyRoot.count == 2)
        #expect(Set(onlyRoot).count == 2)
        #expect(onlyRoot.allSatisfy { sema.symbols.parentSymbol(for: $0) == root })
        #expect(helpers.collectMemberFunctionCandidates(
            named: ctx.interner.intern("hidden"), receiverType: receiver, sema: sema, interner: ctx.interner
        ).isEmpty)

        let calls = memberCallExprIDs(named: "choose", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(calls.count == 2)
        #expect(Set(calls.compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee }) == Set(visible))
    }
}

@Suite
struct ProtectedAccessTests {
    @Test
    func companionAccessUsesLexicalParentChainAndJvmStaticRule() throws {
        let ctx = try semaContext(
            from: [
                "package kotlin.jvm\nannotation class JvmStatic",
                """
            open class A {
                companion object {
                    protected fun companionOnly(): Int = 1
                    @kotlin.jvm.JvmStatic protected fun staticAllowed(): Int = 2
                }

                class NestedDerived : A() {
                    fun lexical(): Int = companionOnly()
                    fun qualified(): Int = A.companionOnly()
                }
            }

            class ExternalDerived : A() {
                fun unqualified(): Int = companionOnly()
                fun qualified(): Int = A.companionOnly()
                fun static(): Int = staticAllowed()
            }

            class OtherOuter {
                class NestedDerived : A() {
                    fun outsideLexicalScope(): Int = companionOnly()
                }
            }

            open class InheritanceBase {
                protected fun inherited(): Int = 3
            }
            open class InheritanceMiddle : InheritanceBase()
            class InheritanceLeaf : InheritanceMiddle() {
                fun transitive(): Int = inherited()
            }
            """,
            ],
            expecting: [.error("KSWIFTK-SEMA-0041", count: 3)],
            includeStdlib: false
        )
        #expect(ctx.sema != nil)
        #expect(ctx.errorDiagnostics.count == 3)
    }

    @Test
    func classpathStubRequiresValidExplicitProtectedReceiver() throws {
        let symbols = SymbolTable()
        let sourceManager = SourceManager()
        let interner = StringInterner()
        let stubFile = sourceManager.addFile(
            path: "RenamedImportedBase.kt",
            contents: Data(), origin: .user, jvmProvenance: .importedClassfile
        )
        func define(_ name: String, kind: SymbolKind, visibility: Visibility, flags: SymbolFlags = []) -> SymbolID {
            let interned = interner.intern(name)
            return symbols.define(
                kind: kind,
                name: interned,
                fqName: [interned],
                declSite: nil,
                visibility: visibility,
                flags: flags
            )
        }

        let base = define("ClasspathBase", kind: .class, visibility: .public, flags: [.importedLibrary])
        let member = define("protectedMember", kind: .function, visibility: .protected, flags: [.importedLibrary])
        symbols.setParentSymbol(base, for: member)
        symbols.setSourceFileID(stubFile, for: member)

        let child = define("ClasspathChild", kind: .class, visibility: .public)
        symbols.setDirectSupertypes([base], for: child)
        let grandchild = define("ClasspathGrandchild", kind: .class, visibility: .public)
        symbols.setDirectSupertypes([child], for: grandchild)

        let checker = VisibilityChecker(
            symbols: symbols,
            sourceManager: sourceManager,
            interner: interner
        )
        let protectedMember = try #require(symbols.symbol(member))
        let clientFile = FileID(rawValue: 100)

        #expect(checker.isAccessible(
            protectedMember,
            fromFile: clientFile,
            enclosingClass: child
        ))
        #expect(checker.isAccessible(
            protectedMember,
            fromFile: clientFile,
            enclosingClass: child,
            receiverClass: child,
            receiverIsExplicit: true
        ))
        #expect(!checker.isAccessible(
            protectedMember,
            fromFile: clientFile,
            enclosingClass: child,
            receiverClass: base,
            receiverIsExplicit: true
        ))
        #expect(checker.isAccessible(
            protectedMember,
            fromFile: clientFile,
            enclosingClass: child,
            receiverClass: grandchild,
            receiverIsExplicit: true
        ))
    }
}

@Suite
struct InheritedMemberOverloadWithoutDefaultsTests {
    @Test
    func inheritedMemberBindingArgumentsExactlyBeatsNearerDefaultedMember() throws {
        let ctx = try semaContext(from: """
        interface Dec {
            fun describe(value: String): String = "Dec"
        }
        abstract class AbstractDec : Dec {
            open fun describe(value: String, previous: String? = null): String = "AbstractDec"
        }
        class MyDec : AbstractDec()
        open class Base {
            fun describe(value: String): String = "Base"
        }
        open class Mid : Base() {
            open fun describe(value: String, previous: String? = null): String = "Mid"
        }
        fun Base.ext(value: String): String = "Base.ext"
        fun Mid.ext(value: String, previous: String? = null): String = "Mid.ext"

        fun classMember(): String = Mid().describe("ok")
        fun explicitDefault(): String = Mid().describe("ok", null)
        fun interfaceMember(): String = MyDec().describe("ok")
        fun abstractReceiver(d: AbstractDec): String = d.describe("ok")
        fun extensionReceiver(): String = Mid().ext("ok")
        """, includeStdlib: false)
        let owners = try selectedOwners(in: ctx, names: ["describe", "ext"])
        #expect(owners == ["Base", "Mid", "Dec", "Dec", "ext/2"], "\(owners)")
    }

    @Test
    func inheritedFixedMemberCompetesWithNearerVarargAndGenericOverloads() throws {
        let ctx = try semaContext(from: """
        open class VarargBase { fun pick(x: Int): String = "base" }
        class VarargDerived : VarargBase() { fun pick(vararg x: Int): String = "derived" }
        open class GenericBase { fun pick(x: String): String = "base" }
        class GenericDerived : GenericBase() { fun <T> pick(x: T): String = "derived" }

        fun scalar() = VarargDerived().pick(1)
        fun named() = VarargDerived().pick(x = 1)
        fun spread(xs: IntArray) = VarargDerived().pick(*xs)
        fun many() = VarargDerived().pick(1, 2)
        fun empty() = VarargDerived().pick()
        fun concrete() = GenericDerived().pick("a")
        fun inferred() = GenericDerived().pick(1)
        fun explicit() = GenericDerived().pick<String>("a")
        """)
        let owners = try selectedOwners(in: ctx, names: ["pick"])
        #expect(owners == [
            "VarargBase", "VarargBase", "VarargDerived", "VarargDerived", "VarargDerived",
            "GenericBase", "GenericDerived", "GenericDerived",
        ])
    }

    @Test
    func varargsRemainDistinctAfterMethodTypeParameterAlignment() throws {
        let ctx = try semaContext(from: """
        open class Base {
            fun <T> pick(x: T): String = "base"
            open fun sum(vararg x: Int): String = "parent"
        }
        class Derived : Base() {
            fun <R> pick(vararg x: R): String = "derived"
            override fun sum(vararg x: Int): String = "override"
        }

        fun single() = Derived().pick(1)
        fun several() = Derived().pick(1, 2)
        fun overridden() = Derived().sum(1)
        """)
        let owners = try selectedOwners(in: ctx, names: ["pick", "sum"])
        #expect(owners == ["Base", "Derived", "Derived"])
    }

    private func selectedOwners(in ctx: CompilationContext, names: Set<String>) throws -> [String] {
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var owners: [String] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard let binding = sema.bindings.callBinding(for: id),
                  let callee = sema.symbols.symbol(binding.chosenCallee),
                  names.contains(ctx.interner.resolve(callee.name))
            else { continue }
            if let parentID = sema.symbols.parentSymbol(for: callee.id),
               let parent = sema.symbols.symbol(parentID),
               callee.fqName == parent.fqName + [callee.name]
            {
                owners.append(ctx.interner.resolve(parent.name))
            } else {
                let arity = sema.symbols.functionSignature(for: callee.id)?.parameterTypes.count ?? -1
                owners.append("ext/\(arity)")
            }
        }
        return owners
    }
}
