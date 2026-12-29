#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct JVMCatalogJDKNominalBindingTests {
    private let arrayList = "java/util/ArrayList"
    private let collectionBases: Set<String> = [
        "java/util/AbstractCollection", "java/util/AbstractSet", "java/util/AbstractList",
        "java/util/AbstractMap", "java/util/ListIterator", "java/util/RandomAccess",
    ]

    private func makeContext(stdlibOnly: Bool) -> CompilationContext {
        CompilationContext(
            options: CompilerOptions(
                moduleName: "CatalogJDKNominals", inputs: ["main.kt"], outputPath: "app.jar",
                emit: .jvmJar, target: .hostDefault(), includeStdlib: false, stdlibOnly: stdlibOnly
            ),
            sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
    }

    @Test(arguments: [false, true])
    func linkedJDKOwnersFollowActualCatalogFileIdentity(stdlibOnly: Bool) throws {
        let context = makeContext(stdlibOnly: stdlibOnly)
        try JVMStdlibCatalog.injectDeclarations(into: context)
        let expected = stdlibOnly ? collectionBases.union([arrayList]) : [arrayList]
        #expect(Set(context.jvmCatalogJDKNominalFiles.keys) == expected)
        let actualCatalogNames = try JVMStdlibCatalog.nominalNames(in: context)
        #expect(expected.isSubset(of: actualCatalogNames))
        #expect(Set(context.jvmCatalogJDKNominalFiles.values).isSubset(of: context.jvmStdlibDeclarationFiles))
        let original = try #require(context.jvmCatalogJDKNominalFiles[arrayList])
        let renamed = context.sourceManager.addFile(
            path: "renamed-catalog.kt", contents: context.sourceManager.contents(of: original), origin: .residualStdlib
        )
        context.jvmStdlibDeclarationFiles.remove(original)
        context.jvmStdlibDeclarationFiles.insert(renamed)
        context.jvmCatalogJDKNominalFiles[arrayList] = renamed

        // A real existing JDK class wins over synthetic metadata, but its
        // source projection must be associated with the renamed FileID.
        let index = JVMClasspathIndex()
        let existing = JVMClassInfo(name: arrayList, flags: 0x0011, superclass: "fixture/Existing",
                                    interfaces: [], methods: [])
        index.classes[arrayList] = existing
        let abstract = "java/util/AbstractList"
        if stdlibOnly {
            index.classes[abstract] = JVMClassInfo(name: abstract, flags: 0x0001, superclass: "fixture/Base",
                                                    interfaces: [], methods: [])
        }
        try index.injectJDKPlatformDeclarations(into: context)
        #expect(index.sourceClasses[renamed]?.name == arrayList)
        #expect(index.sourceClasses[renamed]?.superclass == "fixture/Existing")
        #expect(index.sourceClasses[original] == nil)
        #expect(index.classes[arrayList]?.flags == 0x0011)
        if stdlibOnly {
            #expect(index.classes[abstract]?.superclass == "fixture/Base")
            #expect(collectionBases.allSatisfy { index.classes[$0] != nil })
            #expect(index.classes["java/util/AbstractCollection"]?.methods.map(\.descriptor) == [
                "()V", "()I", "()Z", "(Ljava/lang/Object;)Z", "(Ljava/util/Collection;)Z", "()Ljava/util/Iterator;",
            ])
            let inherited = try #require(index.classes["java/util/AbstractCollection"]?.methods.first(where: { $0.name == "containsAll" }))
            #expect(inherited.owner == "java/util/AbstractCollection")
            #expect(inherited.descriptor == "(Ljava/util/Collection;)Z")
            #expect(!inherited.isStatic && !inherited.isInterface && !inherited.isAbstract)
        } else {
            #expect(collectionBases.allSatisfy { index.classes[$0] == nil })
        }
    }

    @Test
    func unownedVirtualPathsCannotClaimJDKNominals() throws {
        let context = makeContext(stdlibOnly: true)
        let source = try JVMStdlibCatalog.read("declarations/JavaArrayList.kt")
        let collections = try JVMStdlibCatalog.read("declarations/JavaCollections.kt")
        let user = context.sourceManager.addFile(path: "<kswiftk-jvm>/javaArrayList.kt", contents: source, origin: .user)
        _ = context.sourceManager.addFile(path: "<kswiftk-jvm>/javaCollections.kt", contents: collections, origin: .residualStdlib)
        let index = JVMClasspathIndex()
        try index.injectJDKPlatformDeclarations(into: context)
        #expect(index.sourceClasses[user] == nil)
        #expect(index.classes[arrayList] == nil)
        #expect(collectionBases.allSatisfy { index.classes[$0] == nil })
    }

    @Test
    func missingRealArrayListStillReceivesConstructorContract() throws {
        let context = makeContext(stdlibOnly: false)
        try JVMStdlibCatalog.injectDeclarations(into: context)
        let file = try #require(context.jvmCatalogJDKNominalFiles[arrayList])
        let index = JVMClasspathIndex()
        try index.injectJDKPlatformDeclarations(into: context)
        #expect(index.sourceClasses[file]?.name == arrayList)
        #expect(index.classes[arrayList]?.methods.map(\.descriptor) == ["()V"])
    }
}
#endif
