import ParserProofs.ASTModifiers

namespace ParserProofs.Tests.ASTModifiers

open ParserProofs.ASTModifiers

example : plan (.local false) [.private, .private, .lateinit, .lateinit] =
    [⟨0, .localInapplicable⟩, ⟨1, .repeated⟩, ⟨2, .immutableLateinit⟩, ⟨3, .repeated⟩] := by
  decide

example : plan (.local true) [.lateinit, .lateinit] = [⟨1, .repeated⟩] := by decide

example : plan (.parameter .function) [.private, .protected, .val, .private, .internal] =
    [⟨2, .valVar⟩, ⟨3, .repeated⟩, ⟨0, .parameterInapplicable⟩, ⟨1, .conflict 0⟩,
      ⟨4, .conflict 0⟩] := by
  decide

example : plan (.parameter .primaryProperty) [.private, .abstract, .open, .val] =
    [⟨0, .conflict 1⟩, ⟨1, .abstractProperty⟩, ⟨1, .conflict 0⟩, ⟨2, .conflict 0⟩] := by
  decide

example : plan (.parameter .primaryParameter) [.public, .vararg] =
    [⟨0, .parameterInapplicable⟩] := by decide

example : plan (.parameter .inlineFunction) [.crossinline, .noinline] =
    [⟨0, .conflict 1⟩, ⟨1, .conflict 0⟩] := by decide

example : plan (.parameter .setter) [.vararg, .noinline, .var, .crossinline] =
    [⟨2, .valVar⟩, ⟨0, .setterVararg⟩, ⟨1, .inlineOnly⟩, ⟨1, .conflict 3⟩, ⟨3, .conflict 1⟩] := by
  decide

example : plan (.parameter .secondaryConstructor) [.var, .noinline, .vararg] =
    [⟨0, .valVar⟩, ⟨1, .inlineOnly⟩] := by decide

end ParserProofs.Tests.ASTModifiers
