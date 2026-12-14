#!/usr/bin/env bash
set -euo pipefail

if (($# < 3)); then
  echo "usage: [JOBS=N] [CORPUS_CORES=N] [CORPUS_MEMORY=SIZE] tools/rebuild.sh OUT VOCABULARY SHARD..." >&2
  exit 64
fi

out=$1
vocabulary=$2
shift 2
jobs=${JOBS:-1}

export TWPIPELINE=${TWPIPELINE:-twpipeline}
export TWP_WORK="$out/work" TWP_BENCHMARKS="$out/benchmarks.jsonl" OUT="$out"
read -r -a twpipeline <<< "$TWPIPELINE"
count=(--orders "1,2,3,4" --floor 20 --unit token --once-per operator)
mkdir -p "$out/shards" "$out/corpus" "$TWP_WORK"

"${twpipeline[@]}" --vocabulary "$vocabulary" "${count[@]}" provenance > "$out/provenance.json"
for shard in "$@"; do
  wc -c "$shard"
done > "$out/shards.txt"

process_shard() {
  local shard=$1 name directory previous stage
  local -a command
  read -r -a command <<< "$TWPIPELINE"
  name=$(basename "$shard")
  directory="$OUT/shards/${name%%.*}"
  [[ -e $directory/done ]] && return 0
  rm -rf "$directory"
  mkdir -p "$directory"
  "${command[@]}" --quiet 01_ingest --input "$shard" > "$directory/01_ingest.jsonl.partial"
  mv "$directory/01_ingest.jsonl.partial" "$directory/01_ingest.jsonl"
  previous=01_ingest
  for stage in 02_normalize 03_segment 04_script 05_lexicon 06_evidence 07_dedup; do
    "${command[@]}" --quiet run --from "$stage" --to "$stage" --out "$directory" < "$directory/$previous.jsonl"
    rm "$directory/$previous.jsonl"
    previous=$stage
  done
  touch "$directory/done"
}
export -f process_shard

printf '%s\0' "$@" | xargs -0 -n 1 -P "$jobs" bash -c 'process_shard "$1"' _

corpus=("${twpipeline[@]}" --quiet)
[[ -n ${CORPUS_CORES:-} ]] && corpus+=(--cores "$CORPUS_CORES")
[[ -n ${CORPUS_MEMORY:-} ]] && corpus+=(--memory "$CORPUS_MEMORY")
directory="$out/corpus"

step() {
  local stage=$1 previous=$2
  shift 2
  [[ -e $directory/$stage.jsonl || -e $directory/11_count.jsonl ]] && return 0
  "${corpus[@]}" run --from "$stage" --to "$stage" --out "$directory" "$@" < "$directory/$previous.jsonl"
  rm "$directory/$previous.jsonl"
}

if [[ ! -e $directory/07_dedup.jsonl && ! -e $directory/08_tokenize.jsonl && ! -e $directory/09_screen.jsonl &&
  ! -e $directory/10_operators.jsonl && ! -e $directory/11_count.jsonl ]]; then
  cat "$out"/shards/*/07_dedup.jsonl | "${corpus[@]}" run --from 07_dedup --to 07_dedup --out "$directory"
  rm "$out"/shards/*/07_dedup.jsonl
fi
step 08_tokenize 07_dedup --vocabulary "$vocabulary"
step 09_screen 08_tokenize --drop
step 10_operators 09_screen
step 11_count 10_operators "${count[@]}"
