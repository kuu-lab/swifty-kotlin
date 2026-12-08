import ParserProofs.ComparableCharEscape

namespace ParserProofs.Runtime.ComparableCharEscape

open ParserProofs.ComparableCharEscape

structure EscapeInput where
  kind : UInt64
  flags : UInt64
  depth : UInt64
  declarationDepth : UInt64

structure EscapeResult where
  decision : UInt64

def useKinds : Array UseKind := #[
  .value, .statement, .memberReceiver, .equalOperand, .notEqualOperand,
  .lessThanOperand, .lessOrEqualOperand, .greaterThanOperand, .greaterOrEqualOperand,
  .otherBinaryOperand, .typeSubject, .whenSubject, .copySource, .assignmentValue,
  .compoundAssignment
]

-- @describe word
def run (input : EscapeInput) : EscapeResult :=
  match useKinds[input.kind.toNat]? with
  | none => ⟨0xffffffffffffffff⟩
  | some kind =>
    let hasFlag := fun mask => (input.flags &&& mask) != 0
    let decision := classify {
      kind
      depth := input.depth.toNat
      declarationDepth := input.declarationDepth.toNat
      namedCompareTo := hasFlag 1
      singleArgument := hasFlag 2
      candidateTarget := hasFlag 4
      charValue := hasFlag 8
    }
    ⟨match decision with
      | .ignore => 0
      | .box => 1
      | .copy => 2⟩

end ParserProofs.Runtime.ComparableCharEscape
