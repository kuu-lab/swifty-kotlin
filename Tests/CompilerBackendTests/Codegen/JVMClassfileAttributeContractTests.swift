@testable import CompilerBackend
@testable import CompilerCore
import Testing

@Suite
struct JVMBootstrapMethodsTests {

    @Test
    func poolOmitsEmptyAttributeAndReusesBootstrapForRepeatedSites() throws {
        let pool = JVMConstantPool()
        #expect(try pool.bootstrapMethodsAttribute() == nil)
        let reference = JVMFunctionReference(name: "impl", parameters: [], result: .unit, owner: "Example")
        for name in ["first", "second"] {
            _ = try pool.invokeDynamic(
                name: name, descriptor: "()Ljava/lang/Runnable;", samDescriptor: "()V",
                implementation: reference, instantiatedDescriptor: "()V"
            )
        }
        let attribute = try #require(try pool.bootstrapMethodsAttribute())
        #expect(try pool.utf8("BootstrapMethods") == attribute.nameIndex)
        #expect(Array(attribute.data) == [0, 1, 0, 7, 0, 3, 0, 15, 0, 14, 0, 15])
    }
}

@Suite
struct JVMInnerClassesTests {
    private func index(_ rows: [(String, String?, String?)]) -> JVMClassFile.ClassIndex {
        let classes = rows.map { name, outer, inner in
            var type = JVMClass(
                name: name, superclass: "java/lang/Object", interfaces: [],
                access: 0x21, functions: [], properties: []
            )
            type.outerName = outer
            type.innerName = inner
            return type
        }
        return JVMClassFile.ClassIndex(JVMProgram(
            internalClassName: "Root", sourceFileName: "sample.kt", functions: [],
            hasMain: false, moduleName: "test", classes: classes
        ))
    }

    @Test
    func followsOutersButOnlySeedsDirectChildrenInDeclarationOrder() throws {
        let classes = index([
            ("Leaf", "Middle", "Leaf"), ("Other", "Root", "Other"),
            ("Middle", "Top", "Middle"), ("Top", "Root", "Top"),
            ("Unrelated", "Other", "Unrelated"), ("Missing", "Absent", "Missing"),
        ])
        let direct = try classes.relevant(owner: "Root", root: "Root", references: [])
        #expect(direct.map(\.name) == ["Other", "Top"])
        let deep = try classes.relevant(owner: "Root", root: "Root", references: ["Unknown", "Leaf", "Missing"])
        #expect(deep.map(\.name) == ["Leaf", "Other", "Middle", "Top"])
        #expect(try classes.relevant(owner: "Absent", root: "Root", references: []).isEmpty)
    }

    @Test
    func cyclesVisitEachNameOnceAndPreserveMultipleRowsForThatName() throws {
        let classes = index([
            ("A", "B", "first"), ("C", "A", "child"), ("B", "A", "second"),
            ("A", "Root", "another"), ("A", "Unavailable", "filtered"),
            ("Self", "Self", "self"),
        ])
        let result = try classes.relevant(owner: "A", root: "Root", references: ["A", "B", "C", "Self"])
        #expect(result.compactMap(\.inner) == ["first", "child", "second", "another", "self"])
    }

    @Test
    func anonymousEntryNeedsAnExplicitReferenceOrItsOwnClass() throws {
        let classes = index([("Anon", "Root", nil)])
        #expect(try classes.relevant(owner: "Root", root: "Root", references: []).isEmpty)
        let selected = try classes.relevant(owner: "Root", root: "Root", references: ["Anon"])
        #expect(selected.map(\.name) == ["Anon"])
        #expect(try classes.relevant(owner: "Anon", root: "Root", references: []).count == 1)
    }
}
