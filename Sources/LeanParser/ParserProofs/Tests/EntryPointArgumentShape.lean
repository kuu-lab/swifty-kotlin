import ParserProofs.EntryPointArgumentShape

namespace ParserProofs.Tests.EntryPointArgumentShape

open ParserProofs.EntryPointArgumentShape

example : resolve { validArrayInput with parameterCount := 0, hasSignature := false } = some .noArguments := by
  decide
example : resolve validArrayInput = some .stringArray := by decide
example : resolve { validArrayInput with arrayProjection := outProjection } = some .stringArray := by decide
example : resolve { validArrayInput with arrayProjection := inProjection } = none := by decide
example : resolve { validArrayInput with arrayProjection := unavailableProjection } = none := by decide
example : resolve { validArrayInput with isSuspend := true } = none := by decide

end ParserProofs.Tests.EntryPointArgumentShape
