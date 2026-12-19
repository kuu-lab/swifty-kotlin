import ParserProofs.FrontendDeclarations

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

example : plan (.parameter .primaryParameter) [.«public», .vararg] =
    [⟨0, .parameterInapplicable⟩] := by decide

example : plan (.parameter .inlineFunction) [.crossinline, .noinline] =
    [⟨0, .conflict 1⟩, ⟨1, .conflict 0⟩] := by decide

example : plan (.parameter .setter) [.vararg, .noinline, .var, .crossinline] =
    [⟨2, .valVar⟩, ⟨0, .setterVararg⟩, ⟨1, .inlineOnly⟩, ⟨1, .conflict 3⟩, ⟨3, .conflict 1⟩] := by
  decide

example : plan (.parameter .secondaryConstructor) [.var, .noinline, .vararg] =
    [⟨0, .valVar⟩, ⟨1, .inlineOnly⟩] := by decide

example : plan .localInterface
    [.funModifier, .«public», .open, .abstract, .sealed, .expect, .actual, .val, .var] = [] := by decide

example : plan .localInterface [.private, .external, .open, .inner, .internal, .protected, .private] =
    [⟨0, .localInterfaceFunctionInapplicable⟩, ⟨1, .localInterfaceClassInapplicable⟩,
      ⟨3, .localInterfaceInapplicable⟩, ⟨4, .localInterfaceFunctionInapplicable⟩,
      ⟨5, .localInterfaceFunctionInapplicable⟩, ⟨6, .localInterfaceFunctionInapplicable⟩] := by
  decide

end ParserProofs.Tests.ASTModifiers
