import ParserProofs.LombokSignatureSelection

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.LombokMatchingCallable

open ParserProofs.LombokSignatureSelection

private def missingWord : UInt64 := 0xffffffffffffffff

private def decodeOptional (word : UInt64) : Option UInt64 :=
  if word == missingWord then none else some word

structure ScanInput where
  candidates : Array UInt64
  kind : UInt64
  owner : UInt64
  arity : UInt64

structure ScanResult where
  indexPlusOne : UInt64

-- @describe word ParserProofs.Runtime.LombokMatchingCallable.run
def run (input : ScanInput) : ScanResult :=
  if input.candidates.size % 3 != 0 then ⟨missingWord⟩
  else
    let candidates := (List.range (input.candidates.size / 3)).map fun index =>
      let offset := index * 3
      let words := input.candidates
      Callable.mk
        (Kind.fromCode (words.getD offset 0))
        (decodeOptional (words.getD (offset + 1) missingWord))
        (decodeOptional (words.getD (offset + 2) missingWord))
    let selected := firstMatchingCallable (Kind.fromCode input.kind) input.owner input.arity candidates
    ⟨selected.elim 0 (fun index => UInt64.ofNat (index + 1))⟩


end ParserProofs.Runtime.LombokMatchingCallable
end

section
namespace ParserProofs.Runtime.LombokSuperclass

open ParserProofs.LombokSignatureSelection

structure ScanInput where
  kinds : Array UInt64

structure ScanResult where
  indexPlusOne : UInt64

-- @describe word ParserProofs.Runtime.LombokSuperclass.run
def run (input : ScanInput) : ScanResult :=
  let selected := firstSuperclass (input.kinds.toList.map Kind.fromCode)
  ⟨selected.elim 0 (fun index => UInt64.ofNat (index + 1))⟩


end ParserProofs.Runtime.LombokSuperclass
end
