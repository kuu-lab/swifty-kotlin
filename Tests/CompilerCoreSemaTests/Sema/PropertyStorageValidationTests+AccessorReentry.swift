@testable import CompilerCore
import Testing

extension AccessorBackingFieldLeanTests {
    @Test
    func nestedBindingLookupPreservesTheOuterAssignmentValue() {
        let arena = ASTArena()
        let interner = StringInterner()
        let diagnostics = DiagnosticEngine()
        let range = SourceRange(
            start: SourceLocation(file: FileID(rawValue: 0), offset: 0),
            end: SourceLocation(file: FileID(rawValue: 0), offset: 1)
        )
        let field = interner.intern("field")
        let value = arena.appendExpr(.nameRef(field, range))
        let assignment = arena.appendExpr(.localAssign(name: field, value: value, range: range))
        let inner = arena.appendExpr(.nameRef(field, range))
        let outerAccessor = PropertyAccessorDecl(range: range, kind: .getter, body: .expr(assignment, range))
        let innerAccessor = PropertyAccessorDecl(range: range, kind: .getter, body: .expr(inner, range))
        let validator = DeclarationPositionValidator(astArena: arena, interner: interner, diagnostics: diagnostics)
        var lookups: [ExprID] = []
        let found = validator.accessorUsesBackingField(outerAccessor) { id in
            lookups.append(id)
            if id == assignment {
                let nested = validator.accessorUsesBackingField(innerAccessor) { candidate in
                    lookups.append(candidate)
                    return candidate == inner
                }
                #expect(nested)
            }
            return id == value
        }
        #expect(found)
        #expect(lookups == [assignment, inner, value])
        #expect(!diagnostics.hasError)
    }
}
