import ParserProofs.SemaPropertiesDelegates

namespace ParserProofs.Tests.IndexedAccessControl

open ParserProofs.IndexedAccessControl

example : step .start ⟨true,false,false,false⟩ = (.finish,.finish) := by native_decide
example : step .start ⟨false,false,false,false⟩ = (.parseExpression,.afterExpression) := by native_decide
example : step .afterExpression ⟨false,true,true,true⟩ = (.consumeComma,.afterComma) := by native_decide
example : step .afterExpression ⟨true,false,true,true⟩ = (.finish,.finish) := by native_decide
example : step .afterExpression ⟨false,false,false,false⟩ = (.finish,.finish) := by native_decide
example : step .afterComma ⟨true,false,false,true⟩ = (.parseExpression,.afterExpression) := by native_decide
example : step .finish ⟨false,false,false,true⟩ = (.accept,.done) := by native_decide
example : step .finish ⟨true,false,false,false⟩ = (.reject,.done) := by native_decide

end ParserProofs.Tests.IndexedAccessControl
