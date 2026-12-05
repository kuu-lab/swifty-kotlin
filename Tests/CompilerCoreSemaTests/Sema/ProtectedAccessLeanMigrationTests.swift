@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ProtectedAccessLeanMigrationTests {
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
            path: "<kswiftk-jvm-import>/fixture/Base.kt",
            contents: Data()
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
