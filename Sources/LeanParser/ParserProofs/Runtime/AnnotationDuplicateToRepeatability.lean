import ParserProofs.AnnotationApplicationAndPolicy

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
open ParserProofs.AnnotationRepeatability

namespace ParserProofs.Runtime.AnnotationDuplicateUses

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  duplicates : Array UInt64

/- Input words alternate between the resolved symbol ID and the normalized
   use-site ID. The output has one Boolean word for each input pair. -/
-- @describe word ParserProofs.Runtime.AnnotationDuplicateUses.run
def run (input : ScanInput) : ScanResult :=
  let uses := (Array.range (input.words.size / 2)).map fun index =>
    (input.words.getD (2 * index) 0, input.words.getD (2 * index + 1) 0)
  ⟨(duplicateMask uses).map fun duplicate => if duplicate then 1 else 0⟩

end ParserProofs.Runtime.AnnotationDuplicateUses
end

section
open ParserProofs.AnnotationRepeatability

namespace ParserProofs.Runtime.AnnotationRepeatability

structure Input where
  hasRepeatable : Bool
  hasJvmRepeatable : Bool

structure Result where
  reject : Bool

-- @describe scalar ParserProofs.Runtime.AnnotationRepeatability.run
def run (input : Input) : Result :=
  ⟨rejectDuplicate input.hasRepeatable input.hasJvmRepeatable⟩

end ParserProofs.Runtime.AnnotationRepeatability
end
