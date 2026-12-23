import ParserProofs.Runtime.NativeLinkerRuntime
import ParserProofs.Runtime.ReflectionMetadataRuntime

namespace ParserProofs.Tests.ArtifactTypedWordPlans

open ParserProofs.Runtime

private def text (value : String) : Array UInt64 :=
  #[value.utf8ByteSize.toUInt64] ++ value.toUTF8.data.map UInt8.toUInt64

private def missing : UInt64 := 0xFFFFFFFFFFFFFFFF

#guard
  let input := #[0, 1, 2, 2, 2] ++ text "2.4.20" ++ text "arm64" ++
    #[missing, missing, missing] ++ text "arm64" ++ #[missing]
  let result := LibraryManifestSchemaFFI.run ⟨input⟩
  result.valid && result.words == #[2, 0]

#guard
  let input := #[1, 1, 2, 2, 2] ++ text "2.4.20" ++ text "arm64" ++
    text "stdlib" ++ text "minimal" ++ text "hash" ++ text "arm64" ++ #[missing]
  let result := LibraryManifestSchemaFFI.run ⟨input⟩
  result.valid && result.words == #[0, 1]

#guard !(LibraryManifestSchemaFFI.run ⟨#[0, 1, 2, 2, 2, 4, 97]⟩).valid

#guard
  let input := #[1, 0, 0] ++ Array.replicate 28 0 ++ #[2, 3]
  let result := LinkPhaseObjectSelectionFFI.run ⟨input⟩
  result.valid && result.source == 2

#guard
  let input := #[0, 0, 0] ++ Array.replicate 28 0 ++ #[0, 3]
  let result := LinkPhaseObjectSelectionFFI.run ⟨input⟩
  result.valid && result.source == 3

#guard !(LinkPhaseObjectSelectionFFI.run ⟨#[0, 0, 0]⟩).valid

end ParserProofs.Tests.ArtifactTypedWordPlans
