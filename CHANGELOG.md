# Changelog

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
