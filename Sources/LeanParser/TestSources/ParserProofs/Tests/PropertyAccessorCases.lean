import ParserProofs.PropertyAccessAndDelegationPlans
import ParserProofs.Runtime.SetterParameter
import ParserProofs.SemaPropertiesDelegates
import ParserProofs.ObjectAccessorScan

section

/- Original module: DelegateHandleStoragePlan. -/

namespace ParserProofs.Tests.DelegateHandleStoragePlan

open ParserProofs.DelegateHandleStoragePlan

theorem encodedPlansStayWithinTheSwiftBridgeRange :
    useGlobal < 4 ∧ useDispatchField < 4 ∧ useImplicitField < 4 ∧ useEnumPropertyHelper < 4 := by decide

end ParserProofs.Tests.DelegateHandleStoragePlan

end

section

/- Original module: PropertyAccessorSlots. -/

set_option warningAsError true

namespace ParserProofs.Tests.PropertyAccessorSlots

open ParserProofs.PropertyAccessorSlots

example :
    plan [
      { inheritedGetterSlot := some 0, inheritedSetterSlot := some 1, mutable := true },
      { inheritedGetterSlot := none, inheritedSetterSlot := none, mutable := true },
      { inheritedGetterSlot := none, inheritedSetterSlot := none, mutable := false }
    ] 2 = { assignments := [⟨0, some 1⟩, ⟨2, some 3⟩, ⟨4, none⟩], nextSlot := 5 } := by
  decide

example :
    freshCount { inheritedGetterSlot := none, inheritedSetterSlot := none, mutable := true } = 2 := by
  decide

end ParserProofs.Tests.PropertyAccessorSlots

end

section

/- Original module: SetterParameter. -/

namespace ParserProofs.Tests.SetterParameter

open ParserProofs.Runtime.SetterParameter

example : run ⟨#[0, 6]⟩ = ⟨0, 0, #[]⟩ := by decide +kernel
example : run ⟨#[1, 2, 6]⟩ = ⟨0, 0, #[]⟩ := by decide +kernel
example : run ⟨#[1, 0, 6, 1, 3, 5, 6, 4, 2, 6, 5, 6, 2]⟩ =
    ⟨10, 0, #[2, 3, 9]⟩ := by decide +kernel
example : run ⟨#[1, 6, 0, 5, 2, 6]⟩ = ⟨2, 5, #[]⟩ := by decide +kernel
example : run ⟨#[1, 0, 5]⟩ = ⟨0, 3, #[2]⟩ := by decide +kernel

end ParserProofs.Tests.SetterParameter

end

section

/- Original module: IndexedAccessControl. -/

namespace ParserProofs.Tests.IndexedAccessControl

open ParserProofs.IndexedAccessControl

example : step .start ⟨true,false,false,false⟩ = (.finish,.finish) := by decide
example : step .start ⟨false,false,false,false⟩ = (.parseExpression,.afterExpression) := by decide
example : step .afterExpression ⟨false,true,true,true⟩ = (.consumeComma,.afterComma) := by decide
example : step .afterExpression ⟨true,false,true,true⟩ = (.finish,.finish) := by decide
example : step .afterExpression ⟨false,false,false,false⟩ = (.finish,.finish) := by decide
example : step .afterComma ⟨true,false,false,true⟩ = (.parseExpression,.afterExpression) := by decide
example : step .finish ⟨false,false,false,true⟩ = (.accept,.done) := by decide
example : step .finish ⟨true,false,false,false⟩ = (.reject,.done) := by decide

end ParserProofs.Tests.IndexedAccessControl

end

section

/- Original module: ObjectAccessorScan. -/

namespace ParserProofs.Tests

open ParserProofs

-- Simple `get() = x`: name(0) get(1) lParen(5) rParen(6) assign(7).
example : oaScan [0, 1, 5, 6, 7] 1 false = 2 := by decide

-- set with brace body.
example : oaScan [0, 2, 5, 0, 6, 8] 1 false = 2 := by decide

-- get preceded by a binary operator (word 256+x) is a use, not a declaration.
example : oaScan [0, 256, 1, 5, 6, 7] 1 false = 0 := by decide

-- get preceded by `!` is skipped.
example : oaScan [0, 12, 1, 5, 6, 7] 1 false = 0 := by decide

-- get inside parens is not at top level.
example : oaScan [5, 1, 5, 6, 7, 6, 0] 1 false = 0 := by decide

-- get inside braces is not at top level.
example : oaScan [8, 1, 5, 6, 7, 9] 1 false = 0 := by decide

-- Nested balanced parens in the parameter list.
example : oaScan [0, 1, 5, 5, 6, 6, 7] 1 false = 2 := by decide

-- Unbalanced parens: candidate fails, no later candidate.
example : oaScan [0, 1, 5, 6] 1 false = 0 := by decide

-- EOF after close paren: incomplete header.
example : oaScan [0, 1, 5, 6] 1 false = 0 := by decide
example : oaScan [0, 1, 5, 6] 1 true = 2 := by decide

-- No assign/brace body start: not an accessor.
example : oaScan [0, 1, 5, 6, 0] 1 false = 0 := by decide

-- Candidates before startIdx are ignored.
example : oaScan [0, 1, 5, 6, 7, 1, 5, 6, 7] 6 false = 6 := by decide

-- Depth priming: tokens before startIdx still affect the depth test —
-- here the second get is inside the brace opened before it.
example : oaScan [8, 1, 5, 6, 7] 2 false = 0 := by decide

-- Later valid candidate wins when the first is dotted... here a use preceded
-- by continuation operator then a real accessor.
example : oaScan [256, 1, 5, 6, 7, 0, 1, 5, 6, 7] 1 false = 7 := by decide

end ParserProofs.Tests

namespace ParserProofs.Tests

example : planObjectLiteralProperty [0, 15, 0] = {} := by native_decide

example : planObjectLiteralProperty [15, 0, 5, 0, 6, 16, 0, 1, 5, 6, 7] =
    { declarationPosition := 6, useDeclarationBuilder := true } := by native_decide

example : planObjectLiteralProperty [16, 17, 0, 18, 0] =
    { declarationPosition := 1, useDeclarationBuilder := true } := by native_decide

example : planObjectLiteralProperty [16, 0, 273, 0, 19, 0, 18, 275, 0, 20, 0] =
    { declarationPosition := 1, useDeclarationBuilder := true } := by native_decide

example : planObjectLiteralProperty [16, 0, 273, 0, 19, 0, 18, 20, 0] =
    { declarationPosition := 1 } := by native_decide

example : planObjectLiteralProperty [16, 5, 0, 19, 0, 6, 20, 0] =
    { declarationPosition := 1 } := by native_decide

example : planObjectLiteralProperty [16, 0, 20, 0, 19, 0, 1, 5, 6, 7, 0] =
    { declarationPosition := 1, suffixCandidates := [.accessors 7] } := by native_decide

example : planObjectLiteralProperty [16, 0, 21, 0, 5, 1, 5, 6, 7, 6] =
    { declarationPosition := 1, suffixCandidates := [.delegate 3] } := by native_decide

example : planObjectLiteralProperty [16, 0, 21, 0, 1, 5, 6, 7, 0] =
    { declarationPosition := 1, suffixCandidates := [.accessors 5, .delegate 3] } := by native_decide

example : planObjectLiteralProperty [16, 0, 20, 0, 1, 5, 6, 7, 0, 2, 5, 0, 6, 8, 9] =
    { declarationPosition := 1, suffixCandidates := [.accessors 5, .accessors 10] } := by native_decide

example : planObjectLiteralProperty [16, 0, 20, 0, 5, 21, 7, 0, 6, 21, 0] =
    { declarationPosition := 1, suffixCandidates := [.delegate 10] } := by native_decide

example : planObjectLiteralProperty [16, 0, 7, 0, 19, 21, 5, 6] =
    { declarationPosition := 1 } := by native_decide

end ParserProofs.Tests

end
