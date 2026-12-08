import ParserProofs.JVMRepeatableAnnotations

namespace ParserProofs.Runtime.JVMRepeatableAnnotationGroups

structure Input where
  descriptors : Array UInt64

structure Result where
  words : Array UInt64

/- Each group is encoded as its size followed by its indices in input order. -/
-- @describe word
def run (input : Input) : Result := Id.run do
  let groups := JVMRepeatableAnnotations.groupIndices input.descriptors
  let mut words := #[]
  for indices in groups do
    words := words.push indices.length.toUInt64
    for index in indices do
      words := words.push index.toUInt64
  return ⟨words⟩

end ParserProofs.Runtime.JVMRepeatableAnnotationGroups
