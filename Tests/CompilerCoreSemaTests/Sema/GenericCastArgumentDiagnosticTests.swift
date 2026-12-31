@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct GenericCastArgumentDiagnosticTests {
    @Test(arguments: [
        ("Box<Items<Int>>", "ItemBox<Int>", false),
        ("Box<Items<Int>>", "ItemBox<Long>", true),
        ("Box<Items<*>>", "ItemBox<Int>", true),
        ("Box<*>", "ItemBox<Int>", true),
        ("Box<out Items<Int>>", "ItemBox<Int>", true),
        ("Box<Items<Int?>>", "ItemBox<Int>", true),
        ("Box<Items<Int>>", "ItemBox<Int?>", true),
        ("Box<Items<Int>>", "Extended<Int, String>", true),
        ("Box<Items<Int>>", "Extended<Int, *>", false),
        ("Box<Two<Int, Long>>", "Repeated<Long>", true),
        ("Box<Two<Int, Int>>", "Repeated<Int>", false),
        ("Any", "Strings", true),
        ("Any", "UnknownItems", false),
        ("Items<String>", "Strings", false),
        ("Nothing?", "Strings?", false),
    ])
    func checksResolvedArguments(source: String, target: String, warned: Bool) throws {
        let context = try semaContext(from: """
        open class Box<T>
        class Items<T>
        class Two<A, B>
        class ItemBox<T> : Box<Items<T>>()
        class Extended<T, U> : Box<Items<T>>()
        class Repeated<T> : Box<Two<T, T>>()
        typealias Strings = Items<String>
        typealias UnknownItems = Items<*>
        fun probe(x: \(source)) = x as \(target)
        """, expecting: warned ? [.anySeverity("KSWIFTK-SEMA-UNCHECKED-CAST")] : [])
        let warnings = context.diagnosticsWithCode("KSWIFTK-SEMA-UNCHECKED-CAST")
        #expect(warnings.count == (warned ? 1 : 0))
        #expect(warnings.allSatisfy { $0.severity == .warning })
    }

    @Test
    func safeCastsCheckNestedAndAliasedListArguments() throws {
        let context = try semaContext(from: """
        open class Box<T>
        class ListBox<T> : Box<List<T>>()
        typealias Strings = List<String>
        fun known(x: Box<List<Int>>) = x as? ListBox<Int>
        fun erased(x: Any) = x as? Strings
        """, expecting: [.anySeverity("KSWIFTK-SEMA-UNCHECKED-CAST")], includeStdlib: true)
        let warnings = context.diagnosticsWithCode("KSWIFTK-SEMA-UNCHECKED-CAST")
        let range = try #require(warnings.first?.primaryRange)
        #expect(warnings.count == 1)
        #expect(context.sourceManager.lineColumn(of: range.start).line == 5)
    }
}
