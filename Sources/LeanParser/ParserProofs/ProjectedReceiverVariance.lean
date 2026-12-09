namespace ParserProofs.ProjectedReceiverVariance

inductive SignatureShape where
  | oneRegular
  | oneInlineOnly
  | twoRegular
  | twoInlineOnly
  | other
  deriving DecidableEq

inductive Rule where
  | always
  | mutableMapRemove

def Rule.allows : Rule → SignatureShape → Bool
  | .always, _ => true
  | .mutableMapRemove, .oneInlineOnly => true
  | .mutableMapRemove, .twoRegular => true
  | .mutableMapRemove, _ => false

def externalLinks : List String := [
  "kk_list_reduceIndexedOrNull", "kk_list_foldRight", "kk_list_foldRightIndexed",
  "kk_list_reduceRight", "kk_list_reduceRightIndexed", "kk_list_reduceRightIndexedOrNull",
  "kk_list_reduceRightOrNull", "kk_list_runningFoldIndexed", "kk_list_runningReduceIndexed",
  "kk_list_scanIndexed", "kk_list_sumBy", "kk_list_sumByDouble", "kk_list_onEach",
  "kk_list_onEachIndexed", "kk_list_maxBy", "kk_list_minBy", "kk_list_maxByOrNull",
  "kk_list_minByOrNull", "kk_list_maxOfOrNull", "kk_list_minOfOrNull", "kk_list_maxOf",
  "kk_list_minOf", "kk_list_maxWith", "kk_list_maxWithOrNull", "kk_list_minWith",
  "kk_list_minWithOrNull", "kk_list_maxOfWith", "kk_list_maxOfWithOrNull", "kk_list_minOfWith",
  "kk_list_minOfWithOrNull", "kk_list_chunked_transform", "kk_list_zip_transform",
  "kk_sequence_firstNotNullOf", "kk_sequence_firstNotNullOfOrNull", "kk_sequence_contains",
  "kk_sequence_indexOf", "kk_sequence_plus_element", "kk_sequence_minus",
  "kk_list_windowed_transform", "kk_array_joinToString_transform", "__kk_set_contains",
  "__kk_map_get"
]

inductive Owner where
  | list
  | set
  | collection
  | sequence
  | map
  | mutableMap

def Owner.name : Owner → String
  | .list => "List"
  | .set => "Set"
  | .collection => "Collection"
  | .sequence => "Sequence"
  | .map => "Map"
  | .mutableMap => "MutableMap"

def Owner.rules : Owner → Rule × List String
  | .list => (.always, [
    "contains", "containsAll", "indexOf", "lastIndexOf", "getOrElse", "elementAtOrElse",
    "binarySearch", "filterIndexed", "reduceIndexedOrNull", "foldRight", "foldRightIndexed",
    "reduceRight", "reduceRightIndexed", "reduceRightIndexedOrNull", "reduceRightOrNull",
    "runningFoldIndexed", "runningReduceIndexed", "scanIndexed", "takeWhile", "dropLastWhile",
    "onEach", "onEachIndexed", "maxByOrNull", "minByOrNull", "minBy", "maxOfOrNull",
    "minOfOrNull", "maxOf", "minOf", "maxWith", "maxWithOrNull", "minWith", "minWithOrNull",
    "maxOfWith", "maxOfWithOrNull", "minOfWith", "minOfWithOrNull", "windowed", "isEmpty"
  ])
  | .set => (.always, [
    "contains", "containsAll", "intersect", "union", "subtract", "isEmpty"
  ])
  | .collection => (.always, [
    "contains", "containsAll", "isEmpty"
  ])
  | .sequence => (.always, [
    "firstNotNullOf", "firstNotNullOfOrNull", "contains", "indexOf"
  ])
  | .map => (.always, [
    "get", "containsKey", "containsValue", "getOrDefault", "getOrElse", "getValue"
  ])
  | .mutableMap => (.mutableMapRemove, ["remove"])

def Owner.all : List Owner := [.list, .set, .collection, .sequence, .map, .mutableMap]

end ParserProofs.ProjectedReceiverVariance
