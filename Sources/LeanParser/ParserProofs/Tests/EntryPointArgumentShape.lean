import ParserProofs.EntryPointArgumentShape

namespace ParserProofs.Tests.EntryPointArgumentShape

open ParserProofs.EntryPointArgumentShape

example : resolve { validArrayInput with parameterCount := 0, hasSignature := false } = some .noArguments := by
  native_decide
example : resolve validArrayInput = some .stringArray := by native_decide
example : resolve { validArrayInput with arrayProjection := outProjection } = some .stringArray := by native_decide
example : resolve { validArrayInput with arrayProjection := inProjection } = none := by native_decide
example : resolve { validArrayInput with arrayProjection := unavailableProjection } = none := by native_decide
example : resolve { validArrayInput with isSuspend := true } = none := by native_decide

end ParserProofs.Tests.EntryPointArgumentShape
