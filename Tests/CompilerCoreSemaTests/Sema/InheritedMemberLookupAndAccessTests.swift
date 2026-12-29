@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import Foundation

@Suite
struct ExplicitInheritedMemberLookupTests {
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
