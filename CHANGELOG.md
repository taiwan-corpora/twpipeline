# Changelog

## 0.1.1 — 2026-12-07

- Requires twfilter 0.2. twfilter 0.2.0 removed `TWFilter::Checks::Erhua.tailed`; 0.1.0 called it
  at startup and stopped with `NoMethodError`.
- The 0.1.0 entry and gem description claimed more than the code does: `07_dedup` counts
  boilerplate types in its summary but flags no record; no stage computes
  dispersion-corrected frequency (`TWPipeline::Frequency` is not called by any stage);
  `03_segment` keeps only four document fields and `01_ingest` discards excluded and residue
  documents, so `--drop` is not the only thing that removes data; `09_count` runs several
  sorts at once, each bounded by `sort -S`, so its peak memory can exceed `--memory`. The
  description now states what 0.1.1 does.

## 0.1.0 — 2026-08-03

First release.

- Nine JSONL stages from raw crawl to n-gram tables: source gating (`01_ingest`),
  MOE punctuation normalization (`02_normalize`), sentence segmentation
  (`03_segment`), character-inventory and lexical-origin filtering (`04_script`,
  `05_lexicon`, both delegated to twfilter 0.1.0), block-level evidence judgment
  (`06_evidence`), exact type deduplication with boilerplate flagging
  (`07_dedup`), Viterbi word segmentation (`08_tokenize`) and external-sort
  n-gram counting with a publication floor and `--once-per host` semantics
  (`09_count`)
- One record contract: stages add fields and typed findings, never remove them;
  `--drop` is the only thing that discards a record
- Resource envelope: `--cores` / `--memory` with `TWP_CORES` / `TWP_MEMORY` and
  autodetection; byte-bounded chunking; counting bounded by `sort -S`, not by a
  hash table
- Per-stage measurement into `work/benchmarks.jsonl` via `getrusage(2)`, rendered
  to BENCHMARKS.md
- HPLT source adapter with the `.tw` ∪ `html_lang` gate, hard regional TLD
  exclusion and an allowlist hook (shipped empty, with 300 documented candidates)
