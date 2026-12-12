@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct BuiltinCompoundAssignmentLeanMigrationTests {
    @Test
    func allowsCharOffsetsAndNullableStringConcatenation() throws {
        _ = try semaContext(from: """
        class Holder(var char: Char)
        class CharSlots {
            operator fun get(index: Int): Char = 'a'
            operator fun set(index: Int, value: Char) {}
        }
        fun test(holder: Holder, chars: CharSlots, value: String?) {
            var char = holder.char
            var text = value
            char += 2
            holder.char -= 2
            chars[0] += 2
            text += char
        }
        """, includeStdlib: false)
    }

    @Test
    func reportsCharCompoundAssignmentAtTheAssignmentRange() throws {
        let ctx = try semaContext(from: """
        fun test() {
            var ch = 'a'
            ch *= 2
        }
        """,
            expecting: [.error("KSWIFTK-SEMA-0002", containing: "No viable builtin Char operator for compound assignment.")],
            includeStdlib: false
        )

        let diagnostic = try #require(ctx.errorDiagnostics.first)
        let range = try #require(diagnostic.primaryRange)
        #expect(ctx.sourceManager.slice(range) == "ch *= 2")
    }

    @Test
    func distinguishesBinaryCharResultsFromCompoundWriteBack() {
        let sema = makeSemaModule().ctx
        let types = sema.types
        for (op, rhs) in [(BinaryOp.subtract, types.charType), (.add, types.stringType), (.add, types.nothingType)] {
            #expect(!BuiltinCompoundAssignmentPolicy.invalidCharArithmetic(op: op, lhs: types.charType, rhs: rhs, types: types))
            #expect(BuiltinCompoundAssignmentPolicy.availability(op: op, lhs: types.charType, rhs: rhs, sema: sema) == .invalidChar)
        }
        let nullableChar = types.makeNullable(types.charType)
        #expect(BuiltinCompoundAssignmentPolicy.invalidCharArithmetic(op: .add, lhs: nullableChar, rhs: types.intType, types: types))
        #expect(BuiltinCompoundAssignmentPolicy.availability(op: .add, lhs: nullableChar, rhs: types.intType, sema: sema) == .invalidChar)
    }

    @Test
    func checksSignednessOfResolvedPrimitiveUpperBounds() {
        let (sema, _, types, interner) = makeSemaModule()
        let name = interner.intern("T")
        let parameter = sema.symbols.define(kind: .typeParameter, name: name, fqName: [name], declSite: nil, visibility: .internal)
        let rhs = types.make(.typeParam(TypeParamType(symbol: parameter)))

        sema.symbols.setTypeParameterUpperBounds([types.uintType], for: parameter)
        #expect(BuiltinCompoundAssignmentPolicy.availability(op: .add, lhs: types.intType, rhs: types.uintType, sema: sema) == .allowed)
        #expect(BuiltinCompoundAssignmentPolicy.availability(op: .add, lhs: types.intType, rhs: rhs, sema: sema) == .unavailable)
        #expect(BuiltinCompoundAssignmentPolicy.availability(op: .add, lhs: types.uintType, rhs: rhs, sema: sema) == .allowed)

        sema.symbols.setTypeParameterUpperBounds([types.intType], for: parameter)
        #expect(BuiltinCompoundAssignmentPolicy.availability(op: .subtract, lhs: types.charType, rhs: rhs, sema: sema) == .allowed)
        #expect(BuiltinCompoundAssignmentPolicy.availability(op: .subtract, lhs: types.uintType, rhs: rhs, sema: sema) == .unavailable)
    }
}
