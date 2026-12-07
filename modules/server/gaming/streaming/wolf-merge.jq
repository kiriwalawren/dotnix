# 3-way merge of Nix-declared Wolf profiles into Wolf's own config.toml (as JSON).
#   $F[0]: current config (Wolf rewrites it on pairing and Wolf UI edits)
#   $B[0]: profiles Nix applied last time
#   $N[0]: profiles Nix declares now
# Anything Wolf UI changed, added or deleted since the last apply wins; untouched entries follow Nix.

# true when every value in $b is still the same in $f; keys only in $f are ignored because Wolf
# adds default fields when it re-serializes the file
def untouched($b; $f):
  if ($b | type) == "object" then
    ($f | type) == "object"
    and all($b | to_entries[]; .key as $k | ($f | has($k)) and untouched(.value; $f[$k]))
  else
    $b == $f
  end;

def by($key): map({ key: .[$key], value: . }) | from_entries;

# items keyed by $key; `merge_item` is applied to [base, nix, file] when an item is in all of b, n and f
def keyed($b; $n; $f; $key; merge_item):
  ($b | by($key)) as $bm
  | ($n | by($key)) as $nm
  | ($f | by($key)) as $fm
  | [
      $f[] as $fi
      | ($fi[$key]) as $k
      | if ($bm | has($k)) | not then $fi
        elif $nm | has($k) then [$bm[$k], $nm[$k], $fi] | merge_item
        elif untouched($bm[$k]; $fi) then empty
        else $fi
        end
    ]
  + [$n[] | select(.[$key] as $k | (($bm | has($k)) or ($fm | has($k))) | not)];

def merge_app: .[0] as $b | .[1] as $n | .[2] as $f | if untouched($b; $f) then $n else $f end;

def merge_profile:
  .[0] as $b | .[1] as $n | .[2] as $f
  | reduce ((($n + $f) | keys_unsorted | unique)[] | select(. != "apps")) as $k ({};
      if ($b | has($k)) and ($f | has($k)) and $f[$k] == $b[$k] then
        (if $n | has($k) then .[$k] = $n[$k] else . end)
      elif $f | has($k) then .[$k] = $f[$k]
      elif ($b | has($k)) | not then .[$k] = $n[$k]
      else .
      end)
  | .apps = keyed($b.apps // []; $n.apps // []; $f.apps // []; "title"; merge_app);

$F[0] + { profiles: keyed($B[0]; $N[0]; $F[0].profiles // []; "id"; merge_profile) }
