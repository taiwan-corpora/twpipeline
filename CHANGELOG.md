# Changelog

## 1.0.0 — 2026-12-14

Changes against 0.1.1. Requires twfilter 1.0.

Taiwan evidence in `06_evidence`:

- A term counts as Taiwan evidence only if OpenCC `s2twp` does not introduce it and it is at
  least `evidence_dominance` times as frequent in Taiwanese text as its simplified form in
  text from China (twfilter 1.0.0, `lib/twfilter/data/taiwan_evidence.tsv`). Of the 144 curated
  terms, 71 count at the default 3.0 (the precision point) and 91 at 2.0 (the recall point); the
  33 terms the converter introduces count at neither; the leakage at both is measured below
- `--evidence-dominance RATIO` sets `evidence_dominance` on the policy named by `--policy` for
  `03_segment` to `06_evidence` and `check`; the default is twfilter's, 3.0. A value below 1.0
  stops with status 1
- Evidence is counted sentence by sentence and summed over the block's records that 04–05 did
  not reject. Counting over the joined texts let a term span two sentences: 我們明天下午要去臺 +
  南火車站找朋友吃飯。 counted 臺南. On a block whose records all pass, the verdict is that of
  `TWFilter::Block.judge` with the same policy and tolerance; specs check this on seven windows
  at both operating points, including the boundary of 2 hits in 200 sentences
- Two sentences of the synthetic shard carried only terms that no longer count at 3.0 (臺北 in
  `hplt-02`, 腳踏車 in `hplt-10`); they now carry 高雄 and 機車, so the shard still tests what it
  did: withheld documents that pass `06_evidence`

Share of sentences kept by stages 01–09 with the source gate off, twfilter 1.0.0, HPLT 3.0, on
the held-out half of sites (CRC-32 of the unit odd; the dominances were derived on the even
half). Traditional rows are `cmn_Hant` of bins 5–10; Simplified rows are `cmn_Hans` of one shard,
converted by OpenCC `s2twp`:

| source                                            |     3.0 |     2.0 |
| ------------------------------------------------- | ------: | ------: |
| Taiwan, Traditional, `.tw`                        | 15.02 % | 16.87 % |
| China, Simplified converted, `.cn` (1 host in 20) |  1.72 % |  3.55 % |
| Taiwan-hosted, Simplified converted, `.tw`        |  6.89 % | 10.60 % |
| Hong Kong, Simplified converted, `.hk`            |  8.09 % | 11.59 % |
| Malaysia, Simplified converted, `.my`             |  4.60 % |  8.17 % |
| Singapore, Simplified converted, `.sg`            |  2.76 % |  4.46 % |
| China, Traditional, `.cn` (1 host in 10)          |  0.36 % |  0.41 % |
| Macau, Traditional, `.mo`                         | 11.96 % | 13.98 % |
| Hong Kong, Traditional, `.hk` (1 host in 10)      | 23.45 % | 24.25 % |

At 3.0, Hong Kong Traditional text passes the evidence rule at 23.45 %, above Taiwan's 15.02 %,
and Macau's at 11.96 %, so the source gate of `01_ingest` remains required.

Han runs and the command line:

- Han runs are those of twfilter, the Unicode script Han (`TWFilter::Han::RUN`), not U+3400–U+9FFF.
  The narrower range left 〇 (U+3007), CJK Extensions B–H and the compatibility ideographs out of
  the tokens, the shingles of `09_screen`, the Han counts of its tally and `--unit char`, and broke
  a run at them: 民國一〇五年 gave 民國一 and 五年, although twfilter had counted the same
  characters as Han in the shape check. Of 988,440 kept sentences of a build over Taiwanese HPLT
  documents, 218 contain such a character (216 〇, 2 𣎴). Tokenized again with the same model they
  gain 273 tokens and no other token changes; on a sample of 49,632 sentences the tables gain 2,
  60, 289 and 538 rows for orders 1–4, all containing those characters, and no row is lost or
  changes its count
- Requires json 2.17 or later. Earlier versions, among them json 2.9.1 of Ruby 3.4, read an invalid
  escape such as `\q` in an HPLT URL as `q`, so `01_ingest` could name another unit than on Ruby
  4.0; from 2.17 on the URL is kept as it stands, as in the twngrams 1.0.0 build
- `twpipeline --version` prints `twpipeline 1.0.0`; the option parser had no version and printed
  `version unknown` with status 1
- A spec keeps every list in `data/` free of duplicate entries
- `provenance` records the preset and every field of the effective twfilter policy (`policy`) and
  the `06_evidence` block size, key and all measured thresholds after `--threshold` and
  `--block-tolerance` (`settings`), so builds at dominance 2.0 and 3.0 have different records and
  equal settings give the same bytes. `settings.count` records the `11_count` orders (sorted,
  without repeats), floor, unit and counting key, and `model` the path and SHA-256 of a saved
  segmentation model; `tools/rebuild.sh` passes the same `11_count` options to the record and to
  the stage. `11_count` counts a repeated order once

Corpus stages, measured on HPLT 3.0 `cmn_Hant` bins 7–10 and shard 6_2. A full build of all nine
shards of bins 5–10 with these stages and twfilter 0.2.0, whose evidence counted all 144 curated
terms over the joined block, was evaluated against twngrams 0.1.0, paired and blind
(`evaluation/0.1.0-0.2.0/` in taiwan-corpora/twngrams): natural prose by people makes up 83.8 % of the
sentences behind the counts, against 39.6 % (Δ +44.2 points, 95 % interval 38.6 to 49.3); spam,
machine-made and China-origin text falls from 48.0 % to 3.4 %; and 99.5 % of the 200 most
widespread 4-grams are natural Taiwanese Mandarin, against 19.5 %. Each item was labeled three times
independently, blind to the version; the majority label counts.
The twngrams 1.0.0 build with these stages and twfilter 1.0.0 was evaluated against that build
in the same way (`evaluation/0.2.0-1.0.0/`): converted or China-origin sentences 2.2 % → 1.4 %
(Δ −0.8 points, 95 % interval −2.6 to 1.0), natural prose 86.2 % → 86.8 %, natural rows among 300
random 4-grams 92.0 % → 97.0 % (Δ +5.0 points, 1.3 to 8.9); the build keeps 22.5 % fewer sentences
and 12.0 % fewer operators.

- `01_ingest` keeps a document when its registrable domain (public_suffix, ICANN section) ends in
  `.tw` or `.台灣` or is one of 26 platforms, and names its unit: the domain, or one blog or user on
  pixnet, blogspot.tw, xuite, udn, yam and tian.yam; `tw.*.yahoo.com` is one unit. The `html_lang`
  gate, the allowlist, `--residue`, `--host-cap` and `data/hplt/` are removed. Documents with an
  HPLT machine-translation probability of 0.4 or more are left out; those with 0.3 or more, or
  promotion 0.7 or more, are `withheld`: they count in their unit's statistics, their sentences are
  dropped. A failing `zstd` stops the stage
- `03_segment` writes only the sentences that pass the shape check and carries the unit
- `06_evidence` fails a block when more than 1 % of its records were rejected by `04_script` or
  `05_lexicon`, whatever `--drop` says, and counts Taiwan evidence over the other records only. The
  share is twpipeline's own threshold, `--block-tolerance` (default 0.01, as in the evaluated
  build; 1 turns the rule off). Blocks are formed from the raw lines and parsed in the workers: 8_1 in
  31 s instead of 62 s, same output
- `07_dedup` keeps one record per unit and sentence, the same in any input order or grouping
- `08_tokenize` keeps tokens per Han run, fits on the live sentences whose
  `crc32("fit|" + text) % 22` is 0, saves `model.json`, reads one with `--model`, and refuses a
  vocabulary whose SHA-256 is not `52a0eed0…b3621` unless `--vocabulary-sha256` names it.
  `tools/build_vocabulary.py` builds that vocabulary from the Ministry of Education's two dictionary
  spreadsheets; it is not distributed
- New `09_screen`: unit statistics and the drops by all-digit domain, blocklist, artifact rate,
  small-unit artifacts, farm account, gibberish unit, spam unit, then by sentence: withheld,
  gibberish, spam lexicon, listed boilerplate sentence (`data/boilerplate.txt`, 341 sentences, exact
  match), a 12-character shingle in 200 or more units. Writes `units.tsv`. `data/blocklist.txt` holds
  11 units
- New `10_operators`: units sharing at least 5 sentence types join into clusters when the shared types
  are a tenth of the larger unit's (`operator_mutual_share`); a cluster then hangs under the larger
  cluster its members copy most from, where a copy shares a fifth of the copying unit's types
  (`operator_copy_share`). An operator is a tree of clusters. On bins 7–10, 6_2 and 5_3 this keeps
  14 named news outlets apart, which joining every link merged into one operator of 11,548 units
- `11_count` (was `09_count`) counts n-grams inside Han runs, once per operator, floor 20 by
  default; one pass per order, its spill sorted and deleted before the next, each sort with half of
  the budget. `--parts`, `--ubiquity` and occurrence counting are removed
- Thresholds are named constants; `--threshold NAME=VALUE` overrides them
- `--drop` applies from `09_screen` on; earlier stages refuse it. Stages after `06_evidence` skip
  rejected records
- `run` writes `<stage>.jsonl.partial` and renames it when its size checks out; sort pipelines run
  under `pipefail` and report a failing program, and compress their spill with `zstd`; a failed
  worker stops the stage with its message; input is cut into chunks by bytes, and `06_evidence`,
  `09_screen` and `11_count` share a chunk among their workers by bytes, not by item count
- `provenance` prints the version and the digests of the code, lists, vocabulary and twfilter
  tables; `tools/rebuild.sh` records them, runs `JOBS` shards at once stage by stage, deleting
  each stage's input, and gives the corpus-wide stages `CORPUS_CORES` and `CORPUS_MEMORY`
- `tools/regression.rb`, `tools/audit_topics.rb`, `tools/gate_report.rb` and `tools/hplt_allowlist.rb`
  are removed; `tools/render_benchmarks.rb` renders a `benchmarks.jsonl` named on the command line,
  peak resident size in GiB
- Requires public_suffix 7.1
- Specs: an end-to-end run of all eleven stages over a synthetic HPLT shard, checked stage by
  stage against a brute-force recount and byte for byte at 1, 2 and 4 cores; the sorts and
  `07_dedup` on more lines than their buffers hold, with ties on every sort key. `CITATION.cff`
  is new and packaged

Reproduced on bins 7–10 and 6_2 with twfilter 0.1.0, `--block-tolerance 1` and the measured
segmentation model. Gated documents 1,532,147 + 1,450,377 (measured 1,532,134 + 1,450,377; 13 were
missing from the measurement's document index); unit verdicts equal on all 111,252 units; kept
sentences 12,551,008 (12,520,741), 12,520,612 of them shared: 30,244 more because a sentence counts
as kept when any of its copies in the unit is in a kept document, where the measurement took the
first copy in file order; the other 152 and 129 come from the 13 documents and from 5 units the
measurement named by full host (`ndap.dils.tku.edu.tw` for `tku.edu.tw`). Counted on the measured kept set,
the tables are 52,054 / 749,011 / 410,293 / 82,081 rows (52,054 / 749,022 / 410,299 / 82,081); the
17 missing rows are n-grams of those 129 sentences.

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
