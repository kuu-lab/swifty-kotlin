import Init.Omega

set_option warningAsError true

namespace ParserProofs.RuntimeObjectDiscovery

abbrev RDPath := List UInt8

structure RDNamedPath where
  name : RDPath
  path : RDPath
  deriving Repr, DecidableEq

structure RDABIEvidence where
  primaryBuildObjects : List RDPath
  secondaryBuildObjects : List RDPath
  flatObjects : List RDNamedPath
  deriving Repr, DecidableEq

structure RDProductDirectoryEvidence where
  name : RDPath
  objects : List RDPath
  abi : RDABIEvidence
  deriving Repr, DecidableEq

structure RDSearchRootEvidence where
  directObjects : List RDPath
  directABI : RDABIEvidence
  productDirectories : List RDProductDirectoryEvidence
  deriving Repr, DecidableEq

structure RDInput where
  roots : List RDSearchRootEvidence
  wholeModuleAllowed : Bool
  wholeModuleObjects : List RDNamedPath
  wholeModuleABI : RDABIEvidence
  deriving Repr, DecidableEq

def rdABIPaths (evidence : RDABIEvidence) : List RDPath :=
  if !evidence.primaryBuildObjects.isEmpty then
    evidence.primaryBuildObjects
  else if !evidence.secondaryBuildObjects.isEmpty then
    evidence.secondaryBuildObjects
  else
    let names := ["RuntimeABI.o".toUTF8.toList, "RuntimeABI.swift.o".toUTF8.toList]
    names.flatMap fun name =>
      (evidence.flatObjects.filter fun candidate => candidate.name == name).map fun candidate => candidate.path

def rdProductPaths (evidence : RDProductDirectoryEvidence) : List RDPath :=
  if evidence.objects.isEmpty then [] else evidence.objects ++ rdABIPaths evidence.abi

def rdRootPaths (evidence : RDSearchRootEvidence) : List RDPath :=
  if !evidence.directObjects.isEmpty then
    evidence.directObjects ++ rdABIPaths evidence.directABI
  else
    match evidence.productDirectories.find? fun directory =>
        (directory.name == "Runtime.build".toUTF8.toList ||
         directory.name == "Runtime-t.build".toUTF8.toList) && !directory.objects.isEmpty with
    | some directory => rdProductPaths directory
    | none => []

def rdFirstRootPaths : List RDSearchRootEvidence → List RDPath
  | [] => []
  | root :: rest =>
    let paths := rdRootPaths root
    if paths.isEmpty then rdFirstRootPaths rest else paths

def rdNamedPaths (names : List RDPath) (candidates : List RDNamedPath) : List RDPath :=
  names.flatMap fun name =>
    (candidates.filter fun candidate => candidate.name == name).map fun candidate => candidate.path

def rdPlan (input : RDInput) : List RDPath :=
  let normalPaths := rdFirstRootPaths input.roots
  if !normalPaths.isEmpty then
    normalPaths
  else if input.wholeModuleAllowed then
    let runtimePaths := rdNamedPaths
      ["Runtime.o".toUTF8.toList, "Runtime.swift.o".toUTF8.toList]
      input.wholeModuleObjects
    if runtimePaths.isEmpty then [] else runtimePaths ++ rdABIPaths input.wholeModuleABI
  else
    []

def rdPath (path : String) : RDPath := path.toUTF8.toList

def rdNamed (name path : String) : RDNamedPath :=
  ⟨rdPath name, rdPath path⟩

def rdNoABI : RDABIEvidence := ⟨[], [], []⟩

theorem rdDirectObjects_precede_product_directories :
    rdRootPaths ⟨[rdPath "RuntimeArray.swift.o"], rdNoABI,
      [⟨rdPath "Runtime.build", [rdPath "Runtime.o"], rdNoABI⟩]⟩ = [rdPath "RuntimeArray.swift.o"] := by
  native_decide

theorem rdFirst_nonempty_product_directory_is_selected :
    rdRootPaths ⟨[], rdNoABI,
      [⟨rdPath "Runtime.build", [], rdNoABI⟩,
       ⟨rdPath "Runtime-t.build", [rdPath "XCBuild/Runtime.o"], rdNoABI⟩,
       ⟨rdPath "Runtime.build", [rdPath "Later/Runtime.o"], rdNoABI⟩]⟩ =
      [rdPath "XCBuild/Runtime.o"] := by
  native_decide

theorem rdFirst_search_root_precedes_later_roots :
    rdFirstRootPaths
      [⟨[rdPath "llbuild/Runtime.swift.o"], rdNoABI, []⟩,
       ⟨[rdPath "scratch/Runtime.swift.o"], rdNoABI, []⟩] =
      [rdPath "llbuild/Runtime.swift.o"] := by
  native_decide

theorem rdPrimary_abi_build_precedes_secondary_and_flat_objects :
    rdABIPaths ⟨[rdPath "RuntimeABI.build/Primary.o"],
      [rdPath "RuntimeABI-t.build/Secondary.o"],
      [rdNamed "RuntimeABI.o" "RuntimeABI.o"]⟩ =
      [rdPath "RuntimeABI.build/Primary.o"] := by
  native_decide

theorem rdSecondary_abi_build_precedes_flat_objects :
    rdABIPaths ⟨[], [rdPath "RuntimeABI-t.build/Secondary.o"],
      [rdNamed "RuntimeABI.o" "RuntimeABI.o"]⟩ =
      [rdPath "RuntimeABI-t.build/Secondary.o"] := by
  native_decide

theorem rdFlat_abi_objects_use_exact_names_and_order :
    rdABIPaths ⟨[], [],
      [rdNamed "Other.o" "Other.o", rdNamed "RuntimeABI.swift.o" "RuntimeABI.swift.o",
       rdNamed "RuntimeABI.o" "RuntimeABI.o"]⟩ =
      [rdPath "RuntimeABI.o", rdPath "RuntimeABI.swift.o"] := by
  native_decide

theorem rdRuntime_objects_merge_with_selected_abi_objects :
    rdRootPaths ⟨[], rdNoABI,
      [⟨rdPath "Runtime-t.build", [rdPath "Runtime-t.build/Runtime.o"],
        ⟨[rdPath "RuntimeABI.build/RuntimeABI.o"], [], []⟩⟩]⟩ =
      [rdPath "Runtime-t.build/Runtime.o", rdPath "RuntimeABI.build/RuntimeABI.o"] := by
  native_decide

theorem rdWhole_module_fallback_uses_exact_names_and_is_gated :
    rdPlan ⟨[], true,
      [rdNamed "Modules/Runtime.o" "Modules/Runtime.o", rdNamed "CompilerCore.o" "CompilerCore.o",
       rdNamed "Runtime.swift.o" "Runtime.swift.o"], rdNoABI⟩ =
      [rdPath "Runtime.swift.o"] := by
  native_decide

theorem rdWhole_module_fallback_is_skipped_when_standard_objects_exist :
    rdPlan ⟨[⟨[rdPath "Runtime.build/Runtime.swift.o"], rdNoABI, []⟩], true,
      [rdNamed "Runtime.o" "Runtime.o"], rdNoABI⟩ =
      [rdPath "Runtime.build/Runtime.swift.o"] := by
  native_decide

theorem rdWhole_module_fallback_is_disabled_without_permission :
    rdPlan ⟨[], false, [rdNamed "Runtime.o" "Runtime.o"], rdNoABI⟩ = [] := by
  native_decide

end ParserProofs.RuntimeObjectDiscovery
