# twpipeline · 臺灣華語語料庫建置流程

[![Gem](https://img.shields.io/gem/v/twpipeline)](https://rubygems.org/gems/twpipeline)
[![DOI](https://zenodo.org/badge/1321433461.svg)](https://doi.org/10.5281/zenodo.25193751)

Corpus construction for Taiwanese Mandarin\* (臺灣華語, `cmn-Hant-TW`): eleven stages that turn the
HPLT 3.0 web crawl into checked, deduplicated, screened and word-segmented sentences, and into
n-gram tables that count how many independent operators use each n-gram. Each stage reads JSONL on
`stdin` and writes JSONL on `stdout`. The [twngrams](https://huggingface.co/datasets/taiwan-corpora/twngrams)
dataset is built with it and records the SHA-256 of the code and lists that built it.

臺灣華語語料庫的建置流程：十一個步驟，把 HPLT 3.0 的網路爬蟲資料變成檢查過、去掉重複、篩過網站、斷好詞的句子，最後算出每個 n-gram 有幾個獨立的經營者在用。每個步驟都從 `stdin` 讀 JSONL，再往 `stdout` 寫 JSONL。[twngrams](https://huggingface.co/datasets/taiwan-corpora/twngrams) 資料集就是用它建置的，資料集裡記著建置時程式碼跟清單的 SHA-256。

**English** · [中文](#中文)

## English

Most of what a web crawl gets wrong is not visible in one sentence: a site that copies, a blog farm
that posts one template under thousands of accounts, a domain that converts simplified text
character by character. twpipeline checks each sentence with
[twfilter](https://github.com/taiwan-corpora/twfilter), judges whole sites on top of that, and
counts an n-gram by the number of independent operators that use it, not by its occurrences. One
machine; no cluster, no database.

| measured                                                                                          | value                                        |
| ------------------------------------------------------------------------------------------------- | -------------------------------------------- |
| full build, HPLT 3.0 `cmn_Hant` bins 5–10: documents → sentences                                  | 113,442,082 → 74,247,278                     |
| natural prose among the counted sentences, twngrams 0.1.0 → 0.2.0 → 1.0.0, two paired evaluations | 39.6 → 83.8 %; 86.2 → 86.8 %                 |
| full build on one MacBook Pro (M5 Max, 128 GB)                                                    | about 7 h, 43.6 CPU-hours, peak RSS 54.8 GiB |
| specs; end-to-end run against an independent recount                                              | 177 examples; equal at every stage           |
| outputs at 1, 2 and 4 cores                                                                       | byte-identical                               |
| line / branch coverage                                                                            | 99.21 % / 95.41 %                            |

### Install

```bash
gem install twpipeline
```

Ruby 3.4 or later. Runtime dependencies: twfilter 1.0, public_suffix 7.1, json 2.17 or later and fiddle. External
programs: `bash`, `sort`, `uniq`, `sed`, `awk`, `cut`, and `zstd` for `.zst` input. GNU `gsort` is
used when it is on the `PATH`; `TWP_SORT` names another sort. The vocabulary tool needs Python 3.12
or later and nothing else.

### Usage

```bash
echo '這個政策有沒有經過評估？' | twpipeline check
```

```json
{
  "text": "這個政策有沒有經過評估？",
  "ok": true,
  "tier": 0,
  "han": 11,
  "evidence": 0,
  "findings": []
}
```

臺北 is Taiwan evidence at the recall point but not at the default precision point:

```bash
echo '颱風明天會經過臺北大家要小心。' | twpipeline check                         # "evidence":0
echo '颱風明天會經過臺北大家要小心。' | twpipeline --evidence-dominance 2 check  # "evidence":1
```

```bash
twpipeline run --from 07_dedup --to 09_screen --vocabulary vocabulary.json --out corpus < shards.jsonl
tools/rebuild.sh build vocabulary.json cmn_Hant/*.jsonl.zst
```

### Stages

| stage          | does                                                                                                                     | method or standard                                                                             |
| -------------- | ------------------------------------------------------------------------------------------------------------------------ | ---------------------------------------------------------------------------------------------- |
| `01_ingest`    | keeps documents by registrable domain, names their unit ([gate](#source-gate)), applies the [register rules](#registers) | [Public Suffix List](https://publicsuffix.org), ICANN section; HPLT web-register probabilities |
| `02_normalize` | normalizes punctuation                                                                                                   | Ministry of Education《重訂標點符號手冊》, through twfilter                                    |
| `03_segment`   | splits documents into sentences, keeps those that pass the policy's shape check                                          | twfilter sentence splitter and policy                                                          |
| `04_script`    | flags simplified characters, characters outside the Ministry's charts, forms left by conversion                          | Ministry charts from 全字庫 CNS 11643 and OpenCC tables, through twfilter                      |
| `05_lexicon`   | flags words of China and other regions, written Cantonese, erhua, literary Chinese                                       | twfilter lexicons                                                                              |
| `06_evidence`  | judges blocks of up to 300 sentences of one document: contamination and [Taiwan evidence](#taiwan-evidence)              | twfilter evidence, summed per sentence; block tolerance measured here                          |
| `07_dedup`     | keeps one record per unit and sentence, a live copy before a withheld one before a rejected one                          | external sort, `LC_ALL=C`                                                                      |
| `08_tokenize`  | fits a word segmenter on a seeded sample and segments every Han run                                                      | unigram word model, Viterbi decoding (Viterbi, 1967), two rounds of hard EM                    |
| `09_screen`    | computes unit statistics and drops units and sentences by the [rules](#rules)                                            | 12-character w-shingles (Broder, 1997) hashed as CRC-32 (RFC 1952) and Adler-32 (RFC 1950)     |
| `10_operators` | joins units that share sentences into operators                                                                          | shared-sentence graph, union-find, copy trees                                                  |
| `11_count`     | counts n-grams inside Han runs, once per operator                                                                        | external sort, `uniq -c`, publication floor                                                    |

Fields added: `01_ingest` `id`, `source`, `url`, `host`, `domain`, `unit`, `kind`, `gate`, `crawl`,
`lang`, `lang_prob`, `doc_score`, `register`, `registers`, `withheld`, `text`, `ok`, `findings`;
`02_normalize` `normalized`; `03_segment` one record per sentence with `id` (`<document>#<n>`),
`doc`, `index`, `han` and the document's `source`, `host`, `unit`, `kind`, `gate`, `register`,
`withheld`; `04_script` `tier`; `06_evidence` `evidence`; `07_dedup` one record per (unit,
sentence) with `id`, `doc`, `unit`, `kind`, `text`, `ok`, `withheld`; `08_tokenize` `tokens`, one
list per Han run; `09_screen` `screen` findings and `units.tsv`; `10_operators` `operator`;
`11_count` TSV tables.

`03_segment` and `07_dedup` project their input into new records; every other stage only adds
fields. A finding is `{check, code, severity, detail}`; a `reject` sets `ok: false`. Rejected
records stay in the stream until `09_screen`, because `06_evidence` counts them in its blocks and
`09_screen` in a unit's statistics. `--drop` applies from `09_screen` on and removes them there and
in `10_operators`; it changes no count, only file sizes. `08_tokenize`, `10_operators` and
`11_count` skip rejected records.

### Source gate

`01_ingest` reads the host of the HPLT `u` field without `www.` and its registrable domain from the
ICANN section of the Public Suffix List (public_suffix 7.1). A document passes when the domain ends
in `.tw` or `.台灣`, or is one of 26 platforms: `pixnet.net`, `xuite.net`, `udn.com`, `yam.com`,
`yahoo.com`, `mobile01.com`, `ptt.cc`, `urcosme.com`, `verywed.com`, `vocus.cc`, `chinatimes.com`,
`ettoday.net`, `setn.com`, `storm.mg`, `thenewslens.com`, `nownews.com`, `ctwant.com`,
`mirrormedia.mg`, `upmedia.mg`, `twreporter.org`, `techbang.com`, `cool3c.com`, `sportsv.net`,
`mashdigi.com`, `peopo.org`, `eslite.com`.

The unit is the registrable domain (kind `domain`), with these exceptions of kind `account`: each
blog on `pixnet.net` (without the `pixnet.net`, `feed`, `panel` and `m` hosts) or `blogspot.tw`;
one unit per user for `blog.xuite.net/<user>`, `m.xuite.net/blog/<user>`, `blog.udn.com/<user>`
(also `classic-blog.udn.com`, `m.blog.udn.com`), `blog.yam.com/<user>` and `<user>.tian.yam.com`.
All `tw.*.yahoo.com` hosts are one unit, `tw.yahoo.com`, of kind `domain`; other `yahoo.com` hosts
are left out. `url.tw` is one unit: only the private section of the list makes its subdomains
registrable.

### Registers

HPLT labels each document with the probabilities of nine web registers; `01_ingest` keeps them in
`registers`. A document with a machine-translation (`MT`) probability of 0.4 or more is left out. A
document with `MT` of 0.3 or more, or a promotion (`IP`) probability of 0.7 or more, is `withheld`:
it passes through stages 02–08 and counts in its unit's statistics, and `09_screen` drops its
sentences before any other rule. The rules were measured under this condition.

### Taiwan evidence

`06_evidence` cuts each document into blocks of up to 300 records not yet rejected, with the
rejected records among them (`--block`, `--group`). A block fails as `contaminated_block` when more than `--block-tolerance` (0.01) of its
records were rejected by `04_script` or `05_lexicon`, and as `no_taiwan_evidence` when the
evidence of its other records is below `evidence_per_100` (1.0) per 100 of them. Evidence is the
number of matches of twfilter's evidence terms, counted in each sentence and summed, so no term
spans two sentences. On a block whose records all pass, the verdict is that of
`TWFilter::Block.judge` under the same policy and tolerance; the specs check this at both
operating points.

A curated term counts only if OpenCC `s2twp` does not introduce it and its dominance, its rate in
Taiwanese text over the rate of its simplified form in text from China, is at least
`evidence_dominance`. `--evidence-dominance RATIO` sets it on the policy named by `--policy`, for
`03_segment` to `06_evidence` and `check`; values below 1.0 are refused.

| `--evidence-dominance` | operating point     | terms that count, of 144 | e.g.                                           |
| ---------------------- | ------------------- | -----------------------: | ---------------------------------------------- |
| 3.0 (default)          | precision           |                       71 | 便當, 捷運, 機車, 健保, 高雄, 有看             |
| 2.0                    | recall              |                       91 | the above and 臺北, 統一發票, 宵夜, 有去, 就醬 |
| any                    | introduced by s2twp |                        0 | 軟體, 網路, 資訊, 列印, 伺服器                 |

The table and the counts behind each dominance are in twfilter
(`lib/twfilter/data/taiwan_evidence.tsv`). What the evidence rule alone lets through: share of
sentences kept by stages 01–09 with the source gate off, HPLT 3.0, on the held-out half of sites
(CRC-32 of the unit odd; the dominances were derived on the even half). Traditional rows are
`cmn_Hant` of bins 5–10; Simplified rows are `cmn_Hans` of one shard, converted by OpenCC `s2twp`.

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

The evidence rule does not replace the source gate of `01_ingest`. Its terms are everyday
Taiwanese usage that text from elsewhere shares: at 3.0, Hong Kong Traditional text passes more
often than Taiwanese text (23.45 % against 15.02 %), Macau's at 11.96 %. The gate decides origin;
the evidence rule removes blocks that carry no Taiwan signal at all.

### Rules

Every threshold is a measured value and can be changed with `--threshold NAME=VALUE` (repeatable).
Evidence comes from HPLT 3.0 `cmn_Hant` bins 7–10 and shard 6_2: a 600-sentence tuning sample
labeled N (natural prose by a person), A (Taiwanese advertising or boilerplate), S (spam or
machine-made), C (converted or of Chinese origin) and U (undecidable), and seeded inspections of
flagged units.

| rule                 | stage | threshold                                                                                                                                          | evidence                                                                                                                                 |
| -------------------- | ----- | -------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------- |
| machine translation  | 01    | `excluded_machine_translation=0.4`                                                                                                                 | the threshold published with the register labels for Chinese                                                                             |
| weak MT              | 01    | `withheld_machine_translation=0.3`                                                                                                                 | removed 9 S, 1 A, 1 C, 1 U and 0 N of the tuning sample                                                                                  |
| promotion            | 01    | `withheld_promotion=0.7`                                                                                                                           | removed 40 of 92 A and 29 of 402 N, mostly bookstore excerpts                                                                            |
| contaminated block   | 06    | `--block-tolerance 0.01`: a block fails when more than 1 % of its records were rejected by 04–05                                                   | 0 of 28 labeled sentences bad in blocks with at most 1 % rejected; every band above holds 12 % or more China-origin or spam              |
| Taiwan evidence      | 06    | `--evidence-dominance 3.0`; at least 1 counted term per 100 records not rejected                                                                   | twfilter 1.0.0: the term is not introduced by s2twp and is 3 times as frequent in Taiwanese text as in text from China; 2.0 recalls more |
| all-digit domain     | 09    | unit `^[0-9]+\.tw$`                                                                                                                                | 6 of 6 inspected domains carried converted text                                                                                          |
| blocklist            | 09    | `data/blocklist.txt`                                                                                                                               | 11 large units inspected on sampled sentences                                                                                            |
| artifact unit        | 09    | `artefact_sentences=200`, `artefact_hits=3`, `artefact_rate=20` per 10,000 sentences                                                               | 0 of 10 false positives above 50 per 10,000; the 4 false positives at 20–50 all had 1–2 hits                                             |
| small artifact unit  | 09    | `small_artefact_sentences=10`, `small_artefact_hits=2`                                                                                             | 50 of 50 inspected units of 10–199 sentences were farms of converted text                                                                |
| farm account         | 09    | `farm_hits=3` sentences with a shingle in `shingle_spread=200` units                                                                               | 15 of 15 sampled accounts outside the loan template were loan, adult or SEO spam                                                         |
| gibberish unit       | 09    | `gibberish_unit_sentences=3`, `gibberish_unit_share=0.1`                                                                                           | 15 of 15 inspected units were spam                                                                                                       |
| spam unit            | 09    | `spam_unit_sentences=3`, `spam_unit_share=0.05`                                                                                                    | 15 of 15 inspected units were spam or advertising                                                                                        |
| gibberish sentence   | 09    | `gibberish_tokens=10`, `gibberish_share=0.9` single-character tokens                                                                               | 36 of 39 random flagged sentences were random characters                                                                                 |
| spam sentence        | 09    | `data/spam_lexicon.txt`                                                                                                                            | 8 S and 0 N of the tuning sample                                                                                                         |
| boilerplate sentence | 09    | `data/boilerplate.txt`, exact match                                                                                                                | interface lines such as 沒有留言：張貼留言 (3,743 units) and 請點擊右方關閉按鈕離開。 (2,915 units)                                      |
| widespread shingle   | 09    | `shingle_spread=200` units                                                                                                                         | taglines, the pixnet repost disclaimer, adult and loan headings                                                                          |
| operator             | 10    | `operator_shared_sentences=5`, `operator_mutual_share=0.1`, `operator_copy_share=0.2`, `operator_sentence_units=50`, `operator_sentence_length=12` | on bins 7–10, 6_2 and 5_3, each of 14 named news outlets stays its own operator; joining every link made one of 11,548 units             |
| floor                | 11    | `--floor 20` operators                                                                                                                             | the publication floor of twngrams                                                                                                        |

**09_screen.** A unit's statistics count its unit-unique sentences after `03_segment`, rejected or
not, and those of them that contain a string of `data/artefacts.txt`. The farm, gibberish and spam
rules count the unit's sentences that passed `06_evidence`, withheld ones included, and the share
rules divide by their number. A shingle is 12 consecutive Han characters, hashed as
`crc32 << 32 | adler32` of its UTF-8 bytes; its spread is the number of units whose passed
sentences contain it, so it depends on everything processed together. Unit rules apply in this
order, first match wins: all-digit domain, blocklist, artifact, small artifact, farm account (kind
`account` only), gibberish unit, spam unit. Then each sentence: withheld, its unit's verdict,
gibberish, spam lexicon, boilerplate, widespread shingle. A dropped sentence gets a `screen` finding
with the rule's name. `units.tsv` in `--out` (default `$TWP_WORK`) holds one row per unit:
`sentences`, `artefacts`, `passed`, `widespread`, `gibberish`, `spam`, `verdict`.

**10_operators.** Two units share a sentence type when both kept a sentence of 12 or more characters
that at most 50 units kept. A unit's size is its number of kept sentences of 12 or more characters.
A pair sharing at least 5 types is mutual when the shared types are at least a tenth of the larger
unit's size; mutual pairs join into clusters (union-find). A pair that is not mutual is a copy when
the shared types are at least a fifth of the smaller unit's size; other pairs are ignored. Each
cluster takes at most one parent: among the larger clusters its members copy from, the one with
the most shared types. A cluster's size is the sum of its units' sizes; on a tie, the cluster whose
first unit sorts first in byte order, or is the longer of two names one of which begins the other,
counts as larger. An operator is a tree of clusters, named after the first unit of its root cluster
in byte order. A blog that copies from two newspapers joins one of them and the newspapers stay
apart; a farm of accounts that copy each other joins as one cluster.

**11_count.** Writes `token_<n>gram.tsv` (or `char_<n>gram.tsv` with `--unit char`) for each order
in `--orders` (default `1,2,3,4`) to `--out` (default `$TWP_WORK/counts`). Each row is
`count<TAB>n-gram`, most frequent first, then by n-gram in byte order; count is the number of
distinct `--once-per` values (default `operator`, then `doc`, then `id`) among the records that
contain the n-gram. An n-gram never crosses the boundary of a Han run, so punctuation, Latin
letters and digits break it. Rows below `--floor` (default 20) are left out.

A Han run is a run of the Unicode script Han, as twfilter counts it (`TWFilter::Han::RUN`): 〇
(U+3007), every CJK extension and the compatibility ideographs belong to it, so 民國一〇五年 is one
run for `08_tokenize`, the shingles of `09_screen` and `11_count`.

### Vocabulary

`08_tokenize` segments over a vocabulary built from two Ministry of Education dictionaries,
《國語辭典簡編本》 and 《重編國語辭典修訂本》. They are published under CC BY-ND 3.0 TW, so the
vocabulary is not distributed; build it from the spreadsheets on the
[Ministry's open-data page](https://language.moe.gov.tw/001/Upload/Files/site_content/M0001/respub/index.html):

```bash
uv run tools/build_vocabulary.py dict_concised_2014_20260929.zip dict_revised_2015_20260929.zip > vocabulary.json
```

The tool takes the 149,327 headwords of 2–8 Han characters, adds the 台 spelling of the 379 that
contain 臺, adds the 1,862 words of `data/corpus_words.txt`, removes 61 numeral-classifier entries
(一個, 一次 …) and writes `{"words": [...]}`: 151,507 words, SHA-256
`52a0eed00e2d230606080d53cc94f039160c09367ace2e93a32b136f611b3621` over the sorted words joined by
newlines. `08_tokenize` refuses any other vocabulary unless `--vocabulary-sha256` names its digest.

The model is a unigram word model: a word costs −log of its relative frequency, any single character
can stand alone, words are at most 8 characters, and the cheapest path is found by Viterbi decoding
in O(8n) for a run of n characters. It is fitted by hard EM: counts of every vocabulary match, then
two rounds of segmenting and recounting, on the unit-unique live sentences (not withheld) whose
`crc32("fit|" + text) % 22` is 0, so the sample does not depend on input order. The model goes to
`<out>/model.json`; `--model PATH` segments with a saved model instead.

### Verification

`bundle exec rake` runs 177 RSpec examples and `rbs -I sig validate`; the specs take about 5 s on
the machine below and carry no corpus data.

| check                    | how                                                                                                                                                                                                                                                      | result                                        |
| ------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------- |
| end to end               | all 11 stages over a synthetic HPLT shard of 28 documents (`spec/support/crawl.rb`); each stage's output, `units.tsv` and four n-gram tables against a recount written separately (`spec/support/recount.rb`: in memory, no sort, no chunks, no workers) | equal at every stage                          |
| core invariance          | the same run at 1, 2 and 4 cores, with a fitted and with a saved segmentation model                                                                                                                                                                      | byte-identical files                          |
| external sorts           | the sorts and `07_dedup` on more lines than their buffers hold, with ties on every sort key                                                                                                                                                              | pass                                          |
| coverage                 | SimpleCov 1.3.2, branch coverage, Ruby 4.0                                                                                                                                                                                                               | lines 99.21 %, branches 95.41 %               |
| mutation                 | mutant 0.17.1, default operators, 149 subjects of `lib` before the 1.0.0 evidence change; `CLI#call`, `HPLT#platform_unit`, `Count#runs_of`, `Ingest#source` and `Screen#unit_rule?` (all `case … in`) excluded                                          | 8,276 of 9,952 mutations killed: 83.15 %      |
| mutation, 1.0.0 changes  | the same run on `Evidence#judge`, `Segmenter.runs` and `CLI#policy`                                                                                                                                                                                      | 222 of 223 killed; the survivor is equivalent |
| rules against their data | bins 7–10 and 6_2 with twfilter 0.1.0, `--block-tolerance 1` and the measured model, against the measurement the rules came from                                                                                                                         | same verdict on all 111,252 units             |

The last check is itemized in [CHANGELOG.md](CHANGELOG.md): kept sentences 12,551,008 against
12,520,741 measured, and where each difference comes from. Mutation testing, with
`gem "mutant-rspec", "0.17.1"` in a local Gemfile:

```bash
OBJC_DISABLE_INITIALIZE_FORK_SAFETY=YES bundle exec mutant run --usage opensource --integration rspec \
  --include lib --require twpipeline --jobs 4 --mutation-timeout 60 \
  --ignore-subject 'TWPipeline::CLI#call' --ignore-subject 'TWPipeline::Sources::HPLT#platform_unit' \
  --ignore-subject 'TWPipeline::Stages::Count#runs_of' --ignore-subject 'TWPipeline::Stages::Ingest#source' \
  --ignore-subject 'TWPipeline::Stages::Screen#unit_rule?' -- 'TWPipeline*'
```

The variable is needed on macOS only; the run takes 1 h 51 min at 4 jobs.

### Provenance

`twpipeline provenance --vocabulary vocabulary.json` prints the version and the SHA-256 of the code
(over the sorted paths and contents of `lib/**/*.rb`), of each list in `data/`, of the vocabulary
file and of its sorted words, with the twfilter version and table digest. It also records the
settings that change verdicts: under `policy`, the preset named by `--policy` and every field of the
twfilter policy it yields, with `evidence_dominance` as set by `--evidence-dominance` (`han_range` as
`[min, max]`, `null` for no upper bound); under `settings`, the `06_evidence` block size and key
(`--block`, `--group`), every measured threshold after `--threshold` and `--block-tolerance`, and
under `settings.count` the options of `11_count`: `orders` (sorted, without repeats), `floor`, `unit`
and `once_per`. With `--model`, `model` gives the path and SHA-256 of the saved segmentation model.
`06_evidence` uses `settings.thresholds.block_tolerance`, not the policy's `block_tolerance`. Builds
at dominance 2.0 and 3.0 therefore have different records; equal settings give the same bytes.
`tools/rebuild.sh` writes the record to `OUT/provenance.json` with the command in `TWPIPELINE`, so
options given there (`TWPIPELINE="twpipeline --evidence-dominance 2"`) reach both the record and
every stage; the script hands the same `11_count` options (`--orders 1,2,3,4 --floor 20 --unit
token --once-per operator`) to the record and to the stage. The dataset publishes the same file, so a build is compared with a release digest by
digest and setting by setting:

```bash
diff <(jq -S 'del(.twfilter.dir, .vocabulary.path)' build/provenance.json) \
     <(jq -S 'del(.twfilter.dir, .vocabulary.path)' provenance.json)
```

### Rebuilding twngrams

twngrams 1.0.0 is built with twpipeline 1.0.0 and twfilter 1.0.0, whose `provenance` gives code
SHA-256 `494eaf875a487facecd5f6509a895950f73a4bb86d4f8d25d3fbaab621b0ebc8`, twfilter table digest
`945e46e2c4042173` and words SHA-256 `52a0eed0…b3621`; compare a build with the dataset's
`provenance.json` as above. twfilter 1.0.1 has the code and tables of 1.0.0, so a build with it gives the
same digests and names twfilter 1.0.1. Source: all nine shards of HPLT 3.0 `cmn_Hant`
quality bins 5–10 (5_1, 5_2, 5_3, 6_1, 6_2, 7_1, 8_1, 9_1, 10_1; 245.6 GB compressed, 113,442,082
documents).

```bash
base=https://data.hplt-project.org/three/sorted
curl -fLO "$base/cmn_Hant.md5"
for shard in 5_1 5_2 5_3 6_1 6_2 7_1 8_1 9_1 10_1; do
  curl -fL --create-dirs -o "cmn_Hant/$shard.jsonl.zst" "$base/cmn_Hant/$shard.jsonl.zst"
done
md5sum -c cmn_Hant.md5

gem install twfilter -v 1.0.1
gem install twpipeline -v 1.0.0 --minimal-deps
tools=$(gem contents twpipeline -v 1.0.0 --show-install-dir)/tools

moe=https://language.moe.gov.tw/001/Upload/Files/site_content/M0001/respub/download
curl -fL -O "$moe/dict_concised_2014_20260929.zip" -O "$moe/dict_revised_2015_20260929.zip"
python3 "$tools/build_vocabulary.py" dict_concised_2014_20260929.zip dict_revised_2015_20260929.zip > vocabulary.json

JOBS=3 TWP_CORES=6 TWP_MEMORY=20G CORPUS_CORES=18 CORPUS_MEMORY=70G \
  bash "$tools/rebuild.sh" build vocabulary.json cmn_Hant/*.jsonl.zst
```

The tables are `build/corpus/token_*gram.tsv`. On a MacBook Pro (Apple M5 Max, 18-core CPU: 6
Super + 12 Performance, 128 GB unified memory) the build took 7.0 hours and 43.6 CPU-hours with the
settings above; peak RSS was 54.8 GiB, in the corpus-wide sort of `07_dedup`, which takes the memory it
is given. The largest intermediate file is `08_tokenize.jsonl`: 124 GB in the 0.2.0 build, which
tokenized the same 349,357,092 sentences.

twngrams was evaluated in two paired blind steps, each under a protocol fixed before the later version
existed: 0.1.0 against 0.2.0, a build that was evaluated but not released, and 0.2.0 against 1.0.0, which
differs from 0.2.0 in the [Taiwan evidence](#taiwan-evidence) rule and the tokenizer's handling of Han
runs. Each step drew 500 sentences per version in proportion to their Han characters, and rows of the
tables; each item received three independent automated labelings, blind to the version, and the
majority label counts.

| sample                                                   | 0.1.0 → 0.2.0                      | 0.2.0 → 1.0.0                   |
| -------------------------------------------------------- | ---------------------------------- | ------------------------------- |
| sentences: natural prose                                 | 39.6 → 83.8 %, +44.2 [38.6, 49.3]  | 86.2 → 86.8 %, +0.6 [−3.7, 4.9] |
| sentences: spam, machine-made, converted or China-origin | 48.0 → 3.4 %, −44.6 [−49.2, −39.8] | 3.6 → 2.0 %, −1.6 [−3.8, 0.5]   |
| sentences: converted or China-origin                     | 9.0 → 1.2 %, −7.8 [−10.7, −5.2]    | 2.2 → 1.4 %, −0.8 [−2.6, 1.0]   |
| 300 random 3-grams: natural                              | 83.7 → 97.7 %, +14.0 [9.5, 18.8]   | 94.3 → 94.7 %, +0.3 [−3.5, 4.1] |
| 300 random 4-grams: natural                              | 58.0 → 94.7 %, +36.7 [30.4, 42.7]  | 92.0 → 97.0 %, +5.0 [1.3, 8.9]  |
| the 200 most widespread 4-grams: natural                 | 19.5 → 99.5 %, +80.0 [73.5, 84.9]  | 99.5 → 99.5 %, 0.0 [−2.3, 2.3]  |

Differences are in percentage points with 95 % Newcombe intervals. Fleiss' κ is 0.734 and 0.600 on the
sentences, 0.821 and 0.450 on the rows; observed agreement is 84.8 and 90.1 %, 93.3 and 94.0 %, chance
agreement 42.9 and 75.3 %, 62.7 and 89.0 %. The evidence rule costs 22.5 % of the sentences and 12.0 % of the
operators. Protocols, scripts, labels and the measures computed from the tables alone are in the
dataset's [evaluation folder](https://huggingface.co/datasets/taiwan-corpora/twngrams/tree/main/evaluation).

`tools/rebuild.sh OUT VOCABULARY SHARD...` writes `OUT/provenance.json` and `OUT/shards.txt`, then
runs `JOBS` shards at a time (default 1), each with `TWP_CORES` and `TWP_MEMORY`, through
`01_ingest` to `07_dedup`, deleting each stage's input once the next has written its output, and
marks a finished shard with `done`. The shards' `07_dedup.jsonl` go through `07_dedup` again
(deduplication gives the same result in any grouping) and are deleted; `08_tokenize` to `11_count`
follow in `OUT/corpus` with `CORPUS_CORES` and `CORPUS_MEMORY`, `09_screen` with `--drop`. Every
stage writes `<stage>.jsonl.partial` and renames it only when its size equals what the stage wrote;
a rerun skips finished shards and stages. `TWPIPELINE` names the command to run.

### Performance

Per-stage totals of the build, from `benchmarks.jsonl` (`getrusage(2)`); per-shard rows are in
[BENCHMARKS.md](BENCHMARKS.md). Stages 01–07 ran three shards at a time with 6 cores and 20 GiB each, so
their wall times overlap; stages 08–11 had 18 cores and 70 GiB. Mean cores is CPU seconds over wall
seconds.

| stage                | records in                                   | wall s  | CPU s  | mean cores | peak RSS | records / wall s |
| -------------------- | -------------------------------------------- | ------- | ------ | ---------- | -------- | ---------------- |
| `01_ingest`          | 113,442,082 documents                        | 2,493.3 | 3,423  | 1.4        | 1.7 GiB  | 45,499           |
| `02_normalize`       | 22,351,241 documents                         | 5,234.1 | 21,283 | 4.1        | 10.1 GiB | 4,270            |
| `03_segment`         | 22,351,241 documents → 428,811,916 sentences | 5,051.7 | 19,445 | 3.8        | 14.3 GiB | 4,425            |
| `04_script`          | 428,811,916                                  | 4,271.4 | 19,417 | 4.5        | 4.5 GiB  | 100,392          |
| `05_lexicon`         | 428,811,916                                  | 6,744.0 | 33,491 | 5.0        | 4.4 GiB  | 63,585           |
| `06_evidence`        | 428,811,916                                  | 3,212.6 | 9,661  | 3.0        | 16.5 GiB | 133,477          |
| `07_dedup`, shards   | 428,811,916 → 379,282,490                    | 2,516.1 | 5,125  | 2.0        | 18.4 GiB | 170,429          |
| `07_dedup`, corpus   | 379,282,490 → 349,357,092                    | 1,829.6 | 3,674  | 2.0        | 54.8 GiB | 207,300          |
| `08_tokenize`        | 349,357,092                                  | 2,445.9 | 10,473 | 4.3        | 6.0 GiB  | 142,835          |
| `09_screen`          | 349,357,092 → 74,247,278                     | 5,321.0 | 18,044 | 3.4        | 37.6 GiB | 65,657           |
| `10_operators`       | 74,247,278                                   | 631.8   | 1,776  | 2.8        | 22.2 GiB | 117,520          |
| `11_count`, 4 orders | 74,247,278                                   | 4,040.3 | 11,013 | 2.7        | 33.5 GiB | 18,377           |

Work per stage is linear in the input except for the external sorts (`07_dedup`, the shingle spread
of `09_screen`, the pair table of `10_operators`, `11_count`), which are O(n log n) in their keys
and bounded in memory by `sort -S`. `10_operators` emits at most C(50, 2) = 1,225 unit pairs per
sentence type; `11_count` makes one pass per order. Peak RSS is the process's high-water mark plus
that of its largest child.

### Limitations

| limit                                                                                        | measured                           |
| -------------------------------------------------------------------------------------------- | ---------------------------------- |
| segmentation, 300 reference sentences: token F1 / boundary F1                                | 0.836 / 0.939                      |
| reference words of two or more characters split into smaller tokens                          | 13.2 %                             |
| operator merges found correct, 30 random / 30 largest operators; a wrong merge lowers counts | 23 / 20                            |
| advertising and boilerplate among 500 sampled sentences                                      | 46 (9.2 %)                         |
| `data/blocklist.txt` and `data/boilerplate.txt` are inspected lists                          | 11 units; 341 exact sentences      |
| mean parallelism achieved                                                                    | 1.4–4.5 cores of 8 or 16 allocated |
| mutations surviving                                                                          | 1,676 of 9,952                     |

### Data files

All five lists are hashed into the provenance record; a spec keeps each free of duplicate entries.

- `data/artefacts.txt`: 71 strings that character-by-character conversion from simplified Chinese
  leaves (以后, 麵對, 復雜 …): candidates
  found in the corpus, minus those that occur in a pool of 368,000 native Taiwanese sentences or
  that inspection found inside food words (麵包, 麵條).
- `data/spam_lexicon.txt`: 37 adult, gambling and loan-advertising strings.
- `data/blocklist.txt`: 11 large units that no general rule catches, inspected on sampled
  sentences: ten found in bins 7–10 and shards 6_2 and 5_3, one in a seven-shard preview build.
- `data/boilerplate.txt`: 341 sentences dropped on exact match: comment-box and pop-up lines of
  blog platforms, source and reprint lines, headline teasers, read from the most widespread short
  sentences of a seven-shard preview build and of the full corpus and labeled one by one. No
  general rule measured separated them from ordinary short sentences such as 為什麼會這樣？.
- `data/corpus_words.txt`: 1,862 words absent from the two dictionaries, from a seeded sample of
  703,325 sentences of bins 7–10: frequency 30 or more, pointwise mutual information (Church &
  Hanks, 1989) over the weakest split 3 or more, branching entropy (Tanaka-Ishii, 2005) 2.0 or more
  on both sides, no function word, numeral or demonstrative first, no particle or classifier last,
  and not made of dictionary words.

### Commands and options

```bash
twpipeline 04_script < sentences.jsonl | twpipeline lexicon > checked.jsonl
twpipeline run --from 07_dedup --to 09_screen --vocabulary vocabulary.json --out corpus < shards.jsonl
twpipeline stages
twpipeline provenance --vocabulary vocabulary.json
twpipeline resources --cores 8 --memory 16G
twpipeline --version
```

`run` executes the stages from `--from` to `--to` (default: all), reads the first stage's input
from `stdin` and writes each stage's output to `<out>/<stage>.jsonl` (default `$TWP_WORK/run`). A
stage can be named without its number (`lexicon` is `05_lexicon`). `check` normalizes the
punctuation of each input line, runs every twfilter check on it and prints the report as JSON.

`--policy` sets the twfilter policy for `03_segment` to `06_evidence` and `check`: `corpus`
(default) admits sentences of 6–60 Han characters, at least 65 % Han; `publishable` 6–40, at least
70 %, the 4,808 characters of the 常用 chart only, strict punctuation, soft lexical markers and
foreign topics rejected; `permissive` sets no shape limits. All three take twfilter's evidence
dominance, 3.0, unless `--evidence-dominance` sets another.

| option                                                                 | stages            | meaning                                                                       |
| ---------------------------------------------------------------------- | ----------------- | ----------------------------------------------------------------------------- |
| `--cores N`, `--memory SIZE`, `--ask`                                  | all               | [resources](#resources)                                                       |
| `--threshold NAME=VALUE`                                               | 01, 06, 09, 10    | change a measured threshold ([rules](#rules))                                 |
| `--policy NAME`                                                        | 03–06, `check`    | `corpus`, `publishable` or `permissive`                                       |
| `--evidence-dominance RATIO`                                           | 03–06, `check`    | [Taiwan evidence](#taiwan-evidence) threshold (3.0; 2.0 is the recall point)  |
| `--drop`                                                               | 09–10             | remove rejected records                                                       |
| `--source NAME`, `--input PATH`                                        | 01                | source adapter (`hplt`); read this file, `.zst` through `zstd -dc`            |
| `--group FIELD`, `--block N`, `--block-tolerance SHARE`                | 06                | block key (`doc`), size (300), share of rejected records a block bears (0.01) |
| `--vocabulary PATH`, `--vocabulary-sha256 HEX`, `--model PATH`         | 08                | [vocabulary](#vocabulary)                                                     |
| `--orders LIST`, `--unit token\|char`, `--floor N`, `--once-per FIELD` | 11                | n-gram orders, unit, floor, counting key                                      |
| `--out PATH`                                                           | `run`, 08, 09, 11 | output directory                                                              |
| `--from STAGE`, `--to STAGE`                                           | `run`             | first and last stage                                                          |
| `--quiet`                                                              | all               | no measurement line on `stderr`                                               |

### Resources

Cores and memory come from `--cores` and `--memory` (`512M`, `8G`, …), then `TWP_CORES` and
`TWP_MEMORY`, then the machine: all cores and half of physical memory. `--ask` prompts for both;
`twpipeline resources` prints the result.

Stages read their input in chunks of `memory / 32` bytes (at most 1 GiB or 500,000 lines;
`TWP_CHUNK_BYTES` overrides) and fork one worker per core for each chunk; output keeps the input
order, and a failing worker stops the stage with its error. `06_evidence` cuts chunks only between
blocks, `09_screen` only between units and `11_count` only between runs of one `--once-per` value.
Sorts run with `LC_ALL=C`, `-S` at a share of 80 % of `--memory`, `--parallel` at `--cores`,
temporary files in `$TWP_WORK/tmp` compressed with `zstd` when it is on the `PATH`, under
`pipefail` with the exit status checked. `08_tokenize`, `09_screen`, `10_operators` and `11_count`
read their input more than once and copy it to `$TWP_WORK/tmp` first when it is not a regular file.

Every stage appends one JSON line to `$TWP_WORK/benchmarks.jsonl` (or `TWP_BENCHMARKS`): wall time,
CPU seconds, mean cores, peak RSS and the stage's own counters; the same line goes to `stderr`
unless `--quiet`. `TWP_WORK` defaults to a `work` directory beside the twpipeline directory, which
for an installed gem is inside the gem repository. Set it.

### Development

```bash
bundle install
bundle exec rake
```

CI (`.github/workflows/main.yml`) also checks rubyfmt 0.14.1, shfmt 3.15.0 and ShellCheck, Ruff
0.17.7, Prettier 3.9.6, specs without Ruby warnings on Ruby 3.4 and 4.0 (Linux x86-64 and arm64,
macOS), and a strict gem build, done twice, whose two results must be byte-identical.

### Citation

```bibtex
@software{patin_twpipeline,
  title     = {twpipeline: Taiwanese Mandarin corpus pipeline},
  author    = {Patin, Den},
  year      = {2026},
  doi       = {10.5281/zenodo.25193751},
  publisher = {Zenodo},
  url       = {https://github.com/taiwan-corpora/twpipeline}
}
```

`10.5281/zenodo.25193751` is the concept DOI and resolves to the latest release; release DOIs are
listed in [CITATION.cff](CITATION.cff). For the counts themselves, cite the
[twngrams](https://huggingface.co/datasets/taiwan-corpora/twngrams) dataset as well.

### References

- Broder, A. Z. (1997). On the resemblance and containment of documents. _Compression and
  Complexity of SEQUENCES 1997_, 21–29. https://doi.org/10.1109/SEQUEN.1997.666900
- Church, K. W., & Hanks, P. (1989). Word association norms, mutual information, and lexicography.
  _Proceedings of the 27th Annual Meeting of the ACL_, 76–83. https://doi.org/10.3115/981623.981633
- Deutsch, P. (1996). _GZIP file format specification version 4.3_ (RFC 1952).
  https://doi.org/10.17487/RFC1952
- Deutsch, P., & Gailly, J.-L. (1996). _ZLIB compressed data format specification version 3.3_
  (RFC 1950). https://doi.org/10.17487/RFC1950
- Tanaka-Ishii, K. (2005). Entropy as an indicator of context boundaries: An experiment using a web
  search engine. _IJCNLP 2005_, LNCS 3651, 93–105. https://doi.org/10.1007/11562214_9
- Viterbi, A. J. (1967). Error bounds for convolutional codes and an asymptotically optimum
  decoding algorithm. _IEEE Transactions on Information Theory_, 13(2), 260–269.
  https://doi.org/10.1109/TIT.1967.1054010

Developed and maintained in Taipei, Taiwan by Den Patin 丁丹旭 (<hi@dpat.in>), independent researcher, linguist and software engineer.

### License

MIT; see [LICENSE](LICENSE): any use, commercial included, provided the copyright notice and the
license text are kept. The lists in `data/` are part of it and were compiled for twpipeline;
`boilerplate.txt` quotes short interface lines as they occur on pages in HPLT 3.0, and
`corpus_words.txt` lists word forms measured in it. Nothing else from a third party is bundled:

| used                                                         | terms                      | how                                   |
| ------------------------------------------------------------ | -------------------------- | ------------------------------------- |
| [twfilter](https://github.com/taiwan-corpora/twfilter)       | MIT, OGDL v1.0, Apache 2.0 | runtime dependency                    |
| [public_suffix](https://github.com/weppos/publicsuffix-ruby) | MIT; its list MPL 2.0      | runtime dependency                    |
| [fiddle](https://github.com/ruby/fiddle)                     | Ruby, BSD-2-Clause         | runtime dependency                    |
| [json](https://github.com/ruby/json)                         | Ruby                       | runtime dependency                    |
| [HPLT 3.0](https://hplt-project.org/datasets/v3.0)           | packaging CC0 1.0          | input, downloaded by the user         |
| 教育部《國語辭典簡編本》、《重編國語辭典修訂本》             | CC BY-ND 3.0 TW            | vocabulary, built locally by the user |

## 中文

網路爬蟲抓到的文字，很多問題看單一句子看不出來：整站複製別人文章的網站、同一份樣板貼在幾千個帳號上的內容農場、把簡體文章逐字轉成繁體的網域。twpipeline 用 [twfilter](https://github.com/taiwan-corpora/twfilter) 一句一句檢查之外，還會判斷整個網站；算 n-gram 的時候，算的是有幾個獨立的經營者在用，不是出現幾次。一臺機器就能跑，不需要叢集，也不用資料庫。

| 量測項目                                                           | 數值                                          |
| ------------------------------------------------------------------ | --------------------------------------------- |
| 完整建置，HPLT 3.0 `cmn_Hant` 分級 5–10：文件 → 句子               | 113,442,082 → 74,247,278                      |
| 計數句子裡的自然文字，twngrams 0.1.0 → 0.2.0 → 1.0.0，兩次成對評估 | 39.6 → 83.8 %；86.2 → 86.8 %                  |
| 一臺 MacBook Pro（M5 Max，128 GB）完整建置                         | 約 7 小時、43.6 CPU 小時，記憶體峰值 54.8 GiB |
| 測試；端對端跑一次再跟獨立重算比對                                 | 177 個範例；每一步都一致                      |
| 用 1、2、4 個核心的輸出                                            | 每個位元組都一樣                              |
| 行覆蓋率／分支覆蓋率                                               | 99.21 %／95.41 %                              |

### 安裝

```bash
gem install twpipeline
```

需要 Ruby 3.4 以上，相依套件是 twfilter 1.0、public_suffix 7.1、json 2.17 以上跟 fiddle。外部程式要有 `bash`、`sort`、`uniq`、`sed`、`awk`、`cut`，讀 `.zst` 要 `zstd`；`PATH` 裡有 GNU 的 `gsort` 就用它，也可以用 `TWP_SORT` 指定別的 sort。建詞表的工具要 Python 3.12 以上，不用裝別的套件。

### 用法

```bash
echo '這個政策有沒有經過評估？' | twpipeline check
```

```json
{
  "text": "這個政策有沒有經過評估？",
  "ok": true,
  "tier": 0,
  "han": 11,
  "evidence": 0,
  "findings": []
}
```

「臺北」在召回率優先的門檻下算臺灣特徵，在預設、精確率優先的門檻下不算：

```bash
echo '颱風明天會經過臺北大家要小心。' | twpipeline check                         # "evidence":0
echo '颱風明天會經過臺北大家要小心。' | twpipeline --evidence-dominance 2 check  # "evidence":1
```

```bash
twpipeline run --from 07_dedup --to 09_screen --vocabulary vocabulary.json --out corpus < shards.jsonl
tools/rebuild.sh build vocabulary.json cmn_Hant/*.jsonl.zst
```

### 十一個步驟

| 步驟           | 做什麼                                                                                 | 方法或標準                                                                          |
| -------------- | -------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------- |
| `01_ingest`    | 依可註冊網域留下文件、決定單位（[來源篩選](#來源篩選)），套用[網頁類型規則](#網頁類型) | [Public Suffix List](https://publicsuffix.org) 的 ICANN 部分；HPLT 的網頁類型機率   |
| `02_normalize` | 統一標點                                                                               | 教育部《重訂標點符號手冊》，透過 twfilter                                           |
| `03_segment`   | 把文件切成句子，只留通過句型檢查的句子                                                 | twfilter 的斷句跟政策                                                               |
| `04_script`    | 標出簡體字、教育部字表以外的字、簡轉繁留下的字形                                       | 全字庫 CNS 11643 的教育部字表跟 OpenCC 的對照表，透過 twfilter                      |
| `05_lexicon`   | 標出中國跟其他地區的用詞、粵語書面語、兒化、文言                                       | twfilter 詞表                                                                       |
| `06_evidence`  | 同一篇文件最多 300 句組成一個區塊，判斷污染跟[臺灣特徵](#臺灣特徵)                     | twfilter 的臺灣特徵，一句一句算再加總；區塊容許值是在這裡量出來的                   |
| `07_dedup`     | 同一個單位的同一句話只留一筆，先留正常的、再來 withheld、最後才是不合格的              | 外部排序，`LC_ALL=C`                                                                |
| `08_tokenize`  | 用固定抽樣的句子訓練斷詞模型，再把每一串漢字斷詞                                       | unigram 詞模型、Viterbi 解碼（Viterbi, 1967）、兩輪 hard EM                         |
| `09_screen`    | 算每個單位的統計，依[規則](#篩選規則)丟掉單位跟句子                                    | 12 字的 w-shingle（Broder, 1997），雜湊用 CRC-32（RFC 1952）跟 Adler-32（RFC 1950） |
| `10_operators` | 把共用句子的單位併成經營者                                                             | 共用句子圖、union-find、抄襲樹                                                      |
| `11_count`     | 在一串漢字裡面算 n-gram，每個經營者只算一次                                            | 外部排序、`uniq -c`、發布門檻                                                       |

各步驟加上的欄位：`01_ingest` 加 `id`、`source`、`url`、`host`、`domain`、`unit`、`kind`、`gate`、`crawl`、`lang`、`lang_prob`、`doc_score`、`register`、`registers`、`withheld`、`text`、`ok`、`findings`；`02_normalize` 加 `normalized`；`03_segment` 每句一筆，有 `id`（`<文件>#<n>`）、`doc`、`index`、`han`，再帶上文件的 `source`、`host`、`unit`、`kind`、`gate`、`register`、`withheld`；`04_script` 加 `tier`；`06_evidence` 加 `evidence`；`07_dedup` 每個（單位，句子）一筆，有 `id`、`doc`、`unit`、`kind`、`text`、`ok`、`withheld`；`08_tokenize` 加 `tokens`，每串漢字一個列表；`09_screen` 加 `screen` 判定，另外寫 `units.tsv`；`10_operators` 加 `operator`；`11_count` 寫 TSV 表格。

`03_segment` 跟 `07_dedup` 會把輸入轉成新的紀錄，其他步驟只加欄位。判定的格式是 `{check, code, severity, detail}`；`reject` 會把 `ok` 設成 `false`。不合格的紀錄會一直留到 `09_screen`，因為 `06_evidence` 判斷區塊、`09_screen` 算單位統計都要用到它們。`--drop` 從 `09_screen` 開始才有作用，會在這一步跟 `10_operators` 把它們拿掉；不會改變任何數字，只會讓檔案變小。`08_tokenize`、`10_operators`、`11_count` 都會跳過不合格的紀錄。

### 來源篩選

`01_ingest` 從 HPLT `u` 欄位的網址拿出主機名稱（去掉 `www.`），再用 Public Suffix List 的 ICANN 部分（public_suffix 7.1）找出可註冊網域。網域結尾是 `.tw` 或 `.台灣`，或是下面 26 個平臺之一，文件才會留下：`pixnet.net`、`xuite.net`、`udn.com`、`yam.com`、`yahoo.com`、`mobile01.com`、`ptt.cc`、`urcosme.com`、`verywed.com`、`vocus.cc`、`chinatimes.com`、`ettoday.net`、`setn.com`、`storm.mg`、`thenewslens.com`、`nownews.com`、`ctwant.com`、`mirrormedia.mg`、`upmedia.mg`、`twreporter.org`、`techbang.com`、`cool3c.com`、`sportsv.net`、`mashdigi.com`、`peopo.org`、`eslite.com`。

單位就是可註冊網域（種類 `domain`），以下例外的種類是 `account`：`pixnet.net`（不含 `pixnet.net` 本身跟 `feed`、`panel`、`m` 這幾個主機）跟 `blogspot.tw` 的每個部落格；`blog.xuite.net/<user>`、`m.xuite.net/blog/<user>`、`blog.udn.com/<user>`（也包括 `classic-blog.udn.com`、`m.blog.udn.com`）、`blog.yam.com/<user>` 跟 `<user>.tian.yam.com` 每個使用者各算一個單位。`tw.*.yahoo.com` 全部算一個單位 `tw.yahoo.com`，種類是 `domain`；其他的 `yahoo.com` 主機不收。`url.tw` 只算一個單位，因為只有清單的私有部分才把它的子網域當成可註冊網域。

### 網頁類型

HPLT 給每篇文件九種網頁類型的機率，`01_ingest` 存在 `registers`。機器翻譯（`MT`）機率 0.4 以上的文件直接不收。`MT` 0.3 以上，或是推銷（`IP`）0.7 以上的文件標成 `withheld`：一樣經過 02 到 08，也算進單位的統計，但 `09_screen` 在其他規則之前就把它們的句子丟掉。規則就是在這個條件下量出來的。

### 臺灣特徵

`06_evidence` 把每篇文件切成區塊，每塊最多 300 筆還沒被判不合格的紀錄，夾在中間的不合格紀錄也在同一塊（`--block`、`--group`）。區塊裡被 `04_script` 或 `05_lexicon` 判不合格的紀錄超過 `--block-tolerance`（0.01），整塊就判成 `contaminated_block`；其他紀錄的臺灣特徵每 100 筆不到 `evidence_per_100`（1.0），就判成 `no_taiwan_evidence`。臺灣特徵是 twfilter 特徵詞的出現次數，每一句分開算再加總，所以一個詞不會跨兩句。區塊裡的紀錄都合格的時候，判定跟同樣政策、同樣容許值的 `TWFilter::Block.judge` 一樣；兩個操作點都有測試檢查。

整理過的詞要符合兩個條件才算：不是 OpenCC `s2twp` 轉出來的，而且優勢倍數（在臺灣文字裡的出現率除以它的簡體寫法在中國的文字裡的出現率）至少是 `evidence_dominance`。`--evidence-dominance RATIO` 會把它設在 `--policy` 指定的政策上，用在 `03_segment` 到 `06_evidence` 跟 `check`；小於 1.0 的值不接受。

| `--evidence-dominance` | 操作點           | 144 個詞裡算的 | 例子                                         |
| ---------------------- | ---------------- | -------------: | -------------------------------------------- |
| 3.0（預設）            | 精確率優先       |             71 | 便當、捷運、機車、健保、高雄、有看           |
| 2.0                    | 召回率優先       |             91 | 上面的再加上臺北、統一發票、宵夜、有去、就醬 |
| 不管多少               | `s2twp` 轉得出來 |              0 | 軟體、網路、資訊、列印、伺服器               |

特徵表跟每個優勢倍數背後的次數都在 twfilter 裡（`lib/twfilter/data/taiwan_evidence.tsv`）。只靠臺灣特徵會放過多少：關掉來源篩選跑 01 到 09 步，在 HPLT 3.0 保留下來的那一半網站上（單位的 CRC-32 是奇數；優勢倍數是在偶數那一半量出來的）收下的句子比例。繁體各列是分級 5–10 的 `cmn_Hant`；簡體各列是一個分片的 `cmn_Hans`，用 OpenCC `s2twp` 轉過。

| 來源                                         |     3.0 |     2.0 |
| -------------------------------------------- | ------: | ------: |
| 臺灣，繁體，`.tw`                            | 15.02 % | 16.87 % |
| 中國，簡體轉換，`.cn`（每 20 個主機取 1 個） |  1.72 % |  3.55 % |
| 臺灣的主機，簡體轉換，`.tw`                  |  6.89 % | 10.60 % |
| 香港，簡體轉換，`.hk`                        |  8.09 % | 11.59 % |
| 馬來西亞，簡體轉換，`.my`                    |  4.60 % |  8.17 % |
| 新加坡，簡體轉換，`.sg`                      |  2.76 % |  4.46 % |
| 中國，繁體，`.cn`（每 10 個主機取 1 個）     |  0.36 % |  0.41 % |
| 澳門，繁體，`.mo`                            | 11.96 % | 13.98 % |
| 香港，繁體，`.hk`（每 10 個主機取 1 個）     | 23.45 % | 24.25 % |

臺灣特徵取代不了 `01_ingest` 的來源篩選。這些詞是臺灣的日常用語，別的地方的文字也會用：優勢倍數 3.0 的時候，香港的繁體文字比臺灣文字還容易通過（23.45 % 對 15.02 %），澳門的也有 11.96 %。來源由來源篩選決定；臺灣特徵只是把完全沒有臺灣訊號的區塊拿掉。

### 篩選規則

每個門檻都是量出來的，可以用 `--threshold 名稱=數值` 改（可以重複）。根據來自 HPLT 3.0 `cmn_Hant` 的分級 7–10 跟分片 6_2：一份 600 句的調整樣本，標成 N（真人寫的自然文字）、A（臺灣的廣告或樣板文字）、S（垃圾文或機器產生）、C（簡轉繁或來自中國）、U（無法判斷），再加上被標出來的單位的固定抽樣檢查。

| 規則             | 步驟 | 門檻                                                                                                                                               | 根據                                                                                                                  |
| ---------------- | ---- | -------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------- |
| 機器翻譯         | 01   | `excluded_machine_translation=0.4`                                                                                                                 | 網頁類型標記公布的中文門檻                                                                                            |
| 疑似機器翻譯     | 01   | `withheld_machine_translation=0.3`                                                                                                                 | 調整樣本裡拿掉 9 S、1 A、1 C、1 U、0 N                                                                                |
| 推銷             | 01   | `withheld_promotion=0.7`                                                                                                                           | 拿掉 92 A 裡的 40 句、402 N 裡的 29 句，大多是書店的書摘                                                              |
| 污染的區塊       | 06   | `--block-tolerance 0.01`：區塊裡被 04–05 判不合格的紀錄超過 1 % 就整塊不要                                                                         | 不合格不到 1 % 的區塊，標過的 28 句沒有一句有問題；比例更高的每一段，中國來源或垃圾文都有 12 % 以上                   |
| 臺灣特徵         | 06   | `--evidence-dominance 3.0`；沒被判不合格的紀錄每 100 筆至少要有 1 個算數的詞                                                                       | twfilter 1.0.0：詞不是 `s2twp` 轉出來的，在臺灣文字裡的出現率是中國的文字的 3 倍以上；2.0 收得比較多                  |
| 全數字網域       | 09   | 單位符合 `^[0-9]+\.tw$`                                                                                                                            | 檢查的 6 個網域全都是簡轉繁的文字                                                                                     |
| 封鎖清單         | 09   | `data/blocklist.txt`                                                                                                                               | 11 個大單位，抽句子逐一檢查過                                                                                         |
| 轉換錯字單位     | 09   | `artefact_sentences=200`、`artefact_hits=3`、`artefact_rate=20`（每萬句）                                                                          | 每萬句 50 以上的 10 個單位沒有誤判；20–50 之間的 4 個誤判都只有 1–2 句                                                |
| 小型轉換錯字單位 | 09   | `small_artefact_sentences=10`、`small_artefact_hits=2`                                                                                             | 檢查的 50 個 10–199 句的單位全都是簡轉繁的內容農場                                                                    |
| 農場帳號         | 09   | `farm_hits=3` 句含有出現在 `shingle_spread=200` 個單位的片段                                                                                       | 貸款樣板以外抽的 15 個帳號全都是貸款、色情或 SEO 垃圾文                                                               |
| 亂碼單位         | 09   | `gibberish_unit_sentences=3`、`gibberish_unit_share=0.1`                                                                                           | 檢查的 15 個單位全都是垃圾文                                                                                          |
| 垃圾文單位       | 09   | `spam_unit_sentences=3`、`spam_unit_share=0.05`                                                                                                    | 檢查的 15 個單位全都是垃圾文或廣告                                                                                    |
| 亂碼句           | 09   | `gibberish_tokens=10`、單字詞占 `gibberish_share=0.9`                                                                                              | 隨機抽的 39 句裡有 36 句是亂打的字                                                                                    |
| 垃圾詞句         | 09   | `data/spam_lexicon.txt`                                                                                                                            | 調整樣本裡 8 S、0 N                                                                                                   |
| 樣板句           | 09   | `data/boilerplate.txt`，完全相同才算                                                                                                               | 介面文字，像「沒有留言：張貼留言」（3,743 個單位）、「請點擊右方關閉按鈕離開。」（2,915 個單位）                      |
| 到處都有的片段   | 09   | `shingle_spread=200` 個單位                                                                                                                        | 標語、痞客邦的轉載聲明、色情跟貸款的標題                                                                              |
| 經營者           | 10   | `operator_shared_sentences=5`、`operator_mutual_share=0.1`、`operator_copy_share=0.2`、`operator_sentence_units=50`、`operator_sentence_length=12` | 在分級 7–10、6_2、5_3 上，14 家有名的新聞媒體各自是一個經營者；每條連結都併起來的話，會變成一個 11,548 個單位的經營者 |
| 門檻             | 11   | `--floor 20` 個經營者                                                                                                                              | twngrams 的發布門檻                                                                                                   |

**09_screen。** 單位統計算的是 `03_segment` 之後單位內不重複的句子（不管合不合格），以及其中含有 `data/artefacts.txt` 字串的句子。農場、亂碼、垃圾文規則算的是單位裡通過 `06_evidence` 的句子（包括 withheld），比例規則也用這個數字當分母。片段（shingle）是連續 12 個漢字，雜湊值是它 UTF-8 位元組的 `crc32 << 32 | adler32`；片段的分布是有幾個單位的合格句子含有它，所以會受到一起處理的全部資料影響。單位規則照這個順序，先符合的算數：全數字網域、封鎖清單、轉換錯字、小型轉換錯字、農場帳號（只看 `account`）、亂碼單位、垃圾文單位。接著一句一句看：withheld、單位已經被丟掉、亂碼、垃圾詞、樣板句、到處都有的片段。被丟掉的句子會加上一個 `screen` 判定，寫明規則名稱。`--out`（預設 `$TWP_WORK`）裡的 `units.tsv` 每個單位一列：`sentences`、`artefacts`、`passed`、`widespread`、`gibberish`、`spam`、`verdict`。

**10_operators。** 兩個單位都留下同一個 12 字以上、而且最多 50 個單位留下的句子，就算共用一種句子。單位的大小是它留下的 12 字以上句子數。共用 5 種以上、又占大的那個單位一成以上，算互相轉貼，這些單位用 union-find 併成一群；不算互相轉貼、但占小的那個單位兩成以上，算單向抄襲；其他的不算。每一群最多掛在一個比它大的群下面，就是它的成員抄最多種句子的那一群。群的大小是成員大小的總和；一樣大的時候，第一個單位位元組順序比較前面的，或是兩個名稱一個是另一個開頭時比較長的那個，算比較大。一棵樹算一個經營者，用根那一群裡位元組順序最前面的單位命名。所以一個同時抄兩家報社的部落格只會掛在其中一家下面，兩家報社還是分開；互相轉貼的農場帳號會整群一起算。

**11_count。** 依 `--orders`（預設 `1,2,3,4`）的每個長度，在 `--out`（預設 `$TWP_WORK/counts`）寫一個 `token_<n>gram.tsv`（用 `--unit char` 的話是 `char_<n>gram.tsv`）。每列是 `次數<TAB>n-gram`，次數多的在前，一樣多就照 n-gram 的位元組順序；次數是含有這個 n-gram 的紀錄裡，不同的 `--once-per` 值有幾個（預設 `operator`，沒有就用 `doc`，再沒有就用 `id`）。n-gram 不會跨過一串漢字的邊界，所以標點、拉丁字母跟數字都會把它切開。低於 `--floor`（預設 20）的列不寫出來。

一串漢字指的是連續的 Unicode 漢字文字（Han），跟 twfilter 算法一樣（`TWFilter::Han::RUN`）：〇（U+3007）、所有的擴充區跟相容表意字都算在內，所以對 `08_tokenize`、`09_screen` 的片段跟 `11_count` 來說，「民國一〇五年」是一整串。

### 詞表

`08_tokenize` 用的詞表來自教育部的《國語辭典簡編本》跟《重編國語辭典修訂本》。這兩部辭典用 CC BY-ND 3.0 TW 授權，所以詞表不跟著套件散布，要自己從[教育部的開放資料頁](https://language.moe.gov.tw/001/Upload/Files/site_content/M0001/respub/index.html)下載試算表再建：

```bash
uv run tools/build_vocabulary.py dict_concised_2014_20260929.zip dict_revised_2015_20260929.zip > vocabulary.json
```

工具會取 149,327 個 2 到 8 個漢字的詞目，替其中 379 個含「臺」的詞加上「台」的寫法，加入 `data/corpus_words.txt` 的 1,862 個詞，拿掉 61 個數詞加量詞的詞目（一個、一次……），寫出 `{"words": [...]}`：一共 151,507 個詞，排序後用換行接起來的 SHA-256 是 `52a0eed00e2d230606080d53cc94f039160c09367ace2e93a32b136f611b3621`。詞表不一樣的話，`08_tokenize` 會拒絕執行，除非用 `--vocabulary-sha256` 指定它的雜湊值。

模型是 unigram 詞模型：一個詞的成本是它相對頻率的 −log，任何單字都可以自成一詞，詞最長 8 個字，用 Viterbi 解碼找成本最低的切法，一串 n 個字是 O(8n)。訓練用 hard EM：先數每個詞表詞出現的次數，再斷詞、重算，做兩輪；訓練句子是單位內不重複、正常（不是 withheld）而且 `crc32("fit|" + text) % 22` 等於 0 的句子，所以抽樣跟輸入順序無關。模型存在 `<out>/model.json`，`--model PATH` 可以直接拿存好的模型斷詞。

### 驗證

`bundle exec rake` 會跑 177 個 RSpec 範例跟 `rbs -I sig validate`；在下面那臺機器上測試大約 5 秒，測試裡沒有任何語料。

| 檢查                 | 做法                                                                                                                                                                                                               | 結果                                    |
| -------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | --------------------------------------- |
| 端對端               | 拿 28 份文件的合成 HPLT 分片（`spec/support/crawl.rb`）跑完十一個步驟，每一步的輸出、`units.tsv` 跟四個 n-gram 表格，都跟另外寫的重算（`spec/support/recount.rb`：全在記憶體裡，不排序、不分塊、不開工作行程）比對 | 每一步都一致                            |
| 核心數不影響結果     | 同樣的資料用 1、2、4 個核心各跑一次，訓練模型跟用存好的模型都跑                                                                                                                                                    | 每個檔案每個位元組都一樣                |
| 外部排序             | 排序跟 `07_dedup` 用超過緩衝區的行數測，每個排序鍵都有同值                                                                                                                                                         | 通過                                    |
| 覆蓋率               | SimpleCov 1.3.2，含分支覆蓋率，Ruby 4.0                                                                                                                                                                            | 行 99.21 %，分支 95.41 %                |
| 變異測試             | mutant 0.17.1，預設運算子，1.0.0 改臺灣特徵之前 `lib` 的 149 個對象；`CLI#call`、`HPLT#platform_unit`、`Count#runs_of`、`Ingest#source`、`Screen#unit_rule?`（都是 `case … in`）不列入                             | 9,952 個變異殺掉 8,276 個：83.15 %      |
| 變異測試，1.0.0 改動 | 同樣的設定跑 `Evidence#judge`、`Segmenter.runs`、`CLI#policy`                                                                                                                                                      | 223 個殺掉 222 個；存活的那個跟原本等價 |
| 規則對照原始量測     | 分級 7–10 跟 6_2，用 twfilter 0.1.0、`--block-tolerance 1` 跟量測時的模型，跟當初定規則的量測比對                                                                                                                  | 111,252 個單位的判定全部一樣            |

最後一項的細節列在 [CHANGELOG.md](CHANGELOG.md)：留下的句子 12,551,008 句，量測時是 12,520,741 句，以及每個差異從哪裡來。變異測試要在本機的 Gemfile 加上 `gem "mutant-rspec", "0.17.1"`，再跑：

```bash
OBJC_DISABLE_INITIALIZE_FORK_SAFETY=YES bundle exec mutant run --usage opensource --integration rspec \
  --include lib --require twpipeline --jobs 4 --mutation-timeout 60 \
  --ignore-subject 'TWPipeline::CLI#call' --ignore-subject 'TWPipeline::Sources::HPLT#platform_unit' \
  --ignore-subject 'TWPipeline::Stages::Count#runs_of' --ignore-subject 'TWPipeline::Stages::Ingest#source' \
  --ignore-subject 'TWPipeline::Stages::Screen#unit_rule?' -- 'TWPipeline*'
```

這個環境變數只有 macOS 需要；開 4 個工作行程大約跑 1 小時 51 分。

### 來源紀錄

`twpipeline provenance --vocabulary vocabulary.json` 會印出版本，以及程式碼（`lib/**/*.rb` 排序後的路徑跟內容）、`data/` 每份清單、詞表檔案跟排序後詞目的 SHA-256，再加上 twfilter 的版本跟參考表雜湊值。會影響判定的設定也記在裡面：`policy` 是 `--policy` 指定的政策名稱跟它在 twfilter 裡的每一個欄位，`evidence_dominance` 是 `--evidence-dominance` 設的值（`han_range` 寫成 `[最小, 最大]`，沒有上限是 `null`）；`settings` 是 `06_evidence` 的區塊大小跟區塊鍵（`--block`、`--group`），套用 `--threshold` 跟 `--block-tolerance` 之後的每一個門檻，以及 `settings.count` 裡 `11_count` 的選項：`orders`（排好序、不重複）、`floor`、`unit` 跟 `once_per`。用了 `--model` 的話，`model` 記著存好的斷詞模型的路徑跟 SHA-256。`06_evidence` 用的是 `settings.thresholds.block_tolerance`，不是政策裡的 `block_tolerance`。所以優勢倍數 2.0 跟 3.0 的建置紀錄不一樣，設定相同的話每個位元組都一樣。`tools/rebuild.sh` 用 `TWPIPELINE` 裡的指令把紀錄寫進 `OUT/provenance.json`，寫在那裡的選項（`TWPIPELINE="twpipeline --evidence-dominance 2"`）會同時進到紀錄跟每一個步驟；腳本也把同一組 `11_count` 選項（`--orders 1,2,3,4 --floor 20 --unit token --once-per operator`）同時交給紀錄跟這一步。資料集也公開同一份檔案，所以可以逐一比對建置結果跟發布版本的雜湊值跟設定：

```bash
diff <(jq -S 'del(.twfilter.dir, .vocabulary.path)' build/provenance.json) \
     <(jq -S 'del(.twfilter.dir, .vocabulary.path)' provenance.json)
```

### 重建 twngrams

twngrams 1.0.0 用 twpipeline 1.0.0 跟 twfilter 1.0.0 建置，`provenance` 印出的程式碼 SHA-256 是 `494eaf875a487facecd5f6509a895950f73a4bb86d4f8d25d3fbaab621b0ebc8`、twfilter 參考表雜湊值 `945e46e2c4042173`、詞目 SHA-256 `52a0eed0…b3621`；建置結果可以照上面的方法跟資料集的 `provenance.json` 比對。twfilter 1.0.1 的程式碼跟參考表都跟 1.0.0 一樣，所以用它建置會得到同樣的雜湊值，只是記錄的名稱是 twfilter 1.0.1。來源是 HPLT 3.0 `cmn_Hant` 品質分級 5–10 的全部九個分片（5_1、5_2、5_3、6_1、6_2、7_1、8_1、9_1、10_1；壓縮後 245.6 GB，113,442,082 份文件）。

```bash
base=https://data.hplt-project.org/three/sorted
curl -fLO "$base/cmn_Hant.md5"
for shard in 5_1 5_2 5_3 6_1 6_2 7_1 8_1 9_1 10_1; do
  curl -fL --create-dirs -o "cmn_Hant/$shard.jsonl.zst" "$base/cmn_Hant/$shard.jsonl.zst"
done
md5sum -c cmn_Hant.md5

gem install twfilter -v 1.0.1
gem install twpipeline -v 1.0.0 --minimal-deps
tools=$(gem contents twpipeline -v 1.0.0 --show-install-dir)/tools

moe=https://language.moe.gov.tw/001/Upload/Files/site_content/M0001/respub/download
curl -fL -O "$moe/dict_concised_2014_20260929.zip" -O "$moe/dict_revised_2015_20260929.zip"
python3 "$tools/build_vocabulary.py" dict_concised_2014_20260929.zip dict_revised_2015_20260929.zip > vocabulary.json

JOBS=3 TWP_CORES=6 TWP_MEMORY=20G CORPUS_CORES=18 CORPUS_MEMORY=70G \
  bash "$tools/rebuild.sh" build vocabulary.json cmn_Hant/*.jsonl.zst
```

表格在 `build/corpus/token_*gram.tsv`。在 MacBook Pro（Apple M5 Max，18 核心 CPU：6 個 Super 核心加 12 個效能核心，128 GB 統一記憶體）上用上面的設定，建置花了 7.0 個小時、43.6 個 CPU 小時，記憶體峰值 54.8 GiB，出現在 `07_dedup` 的全體排序，這一步給多少記憶體就用多少。最大的中間檔是 `08_tokenize.jsonl`：0.2.0 建置時是 124 GB，那次斷詞的也是同樣的 349,357,092 句。

twngrams 做過兩次成對的盲測，每次的評估方法都在後一個版本出現之前就定案：0.1.0 對 0.2.0（有評估但沒有發布的建置），以及 0.2.0 對 1.0.0；1.0.0 跟 0.2.0 的差別在[臺灣特徵](#臺灣特徵)的規則，以及斷詞器對連續漢字的處理。每次都從兩個版本各依漢字數比例抽 500 句，再抽表格裡的列。每一筆都做三次獨立的自動標記，標記時看不到版本，取多數決。

| 樣本                                   | 0.1.0 → 0.2.0                      | 0.2.0 → 1.0.0                   |
| -------------------------------------- | ---------------------------------- | ------------------------------- |
| 句子：自然文字                         | 39.6 → 83.8 %，+44.2 [38.6, 49.3]  | 86.2 → 86.8 %，+0.6 [−3.7, 4.9] |
| 句子：垃圾文、機器產生、轉換或來自中國 | 48.0 → 3.4 %，−44.6 [−49.2, −39.8] | 3.6 → 2.0 %，−1.6 [−3.8, 0.5]   |
| 句子：轉換或來自中國                   | 9.0 → 1.2 %，−7.8 [−10.7, −5.2]    | 2.2 → 1.4 %，−0.8 [−2.6, 1.0]   |
| 隨機 300 個 3-gram：自然               | 83.7 → 97.7 %，+14.0 [9.5, 18.8]   | 94.3 → 94.7 %，+0.3 [−3.5, 4.1] |
| 隨機 300 個 4-gram：自然               | 58.0 → 94.7 %，+36.7 [30.4, 42.7]  | 92.0 → 97.0 %，+5.0 [1.3, 8.9]  |
| 最多經營者用的 200 個 4-gram：自然     | 19.5 → 99.5 %，+80.0 [73.5, 84.9]  | 99.5 → 99.5 %，0.0 [−2.3, 2.3]  |

差距的單位是百分點，括號裡是 95 % Newcombe 信賴區間。一致性的 Fleiss' κ，句子是 0.734 跟 0.600，表格的列是 0.821 跟 0.450；觀察一致率是 84.8 % 跟 90.1 %、93.3 % 跟 94.0 %，機遇一致率是 42.9 % 跟 75.3 %、62.7 % 跟 89.0 %。臺灣特徵規則會刷掉 22.5 % 的句子跟 12.0 % 的經營者。評估方法、程式、標記，以及只用表格就能算的指標，都在資料集的 [evaluation 資料夾](https://huggingface.co/datasets/taiwan-corpora/twngrams/tree/main/evaluation)。

`tools/rebuild.sh OUT VOCABULARY SHARD...` 先寫 `OUT/provenance.json` 跟 `OUT/shards.txt`，再同時處理 `JOBS` 個分片（預設 1），每個分片用 `TWP_CORES` 跟 `TWP_MEMORY`，從 `01_ingest` 做到 `07_dedup`，下一步寫完就刪掉上一步的檔案，做完的分片會標上 `done`。各分片的 `07_dedup.jsonl` 合起來再跑一次 `07_dedup`（不管怎麼分組，去重的結果都一樣）然後刪掉；接著在 `OUT/corpus` 用 `CORPUS_CORES` 跟 `CORPUS_MEMORY` 跑 `08_tokenize` 到 `11_count`，`09_screen` 會加上 `--drop`。每一步先寫 `<stage>.jsonl.partial`，大小跟這一步寫出的一致才改名；中斷之後重跑會跳過已經做完的分片跟步驟。`TWPIPELINE` 可以指定要執行的指令。

### 效能

這次建置每個步驟的總計，來自 `benchmarks.jsonl`（`getrusage(2)`）；每個分片的數字在 [BENCHMARKS.md](BENCHMARKS.md)。01 到 07 是三個分片同時跑，各用 6 個核心、20 GiB，所以實際時間有重疊；08 到 11 用 18 個核心、70 GiB。平均核心數是 CPU 秒數除以實際秒數。

| 步驟                 | 輸入紀錄數                         | 實際秒數 | CPU 秒數 | 平均核心數 | 記憶體峰值 | 每秒紀錄數 |
| -------------------- | ---------------------------------- | -------- | -------- | ---------- | ---------- | ---------- |
| `01_ingest`          | 113,442,082 份文件                 | 2,493.3  | 3,423    | 1.4        | 1.7 GiB    | 45,499     |
| `02_normalize`       | 22,351,241 份文件                  | 5,234.1  | 21,283   | 4.1        | 10.1 GiB   | 4,270      |
| `03_segment`         | 22,351,241 份文件 → 428,811,916 句 | 5,051.7  | 19,445   | 3.8        | 14.3 GiB   | 4,425      |
| `04_script`          | 428,811,916                        | 4,271.4  | 19,417   | 4.5        | 4.5 GiB    | 100,392    |
| `05_lexicon`         | 428,811,916                        | 6,744.0  | 33,491   | 5.0        | 4.4 GiB    | 63,585     |
| `06_evidence`        | 428,811,916                        | 3,212.6  | 9,661    | 3.0        | 16.5 GiB   | 133,477    |
| `07_dedup`，分片     | 428,811,916 → 379,282,490          | 2,516.1  | 5,125    | 2.0        | 18.4 GiB   | 170,429    |
| `07_dedup`，全體     | 379,282,490 → 349,357,092          | 1,829.6  | 3,674    | 2.0        | 54.8 GiB   | 207,300    |
| `08_tokenize`        | 349,357,092                        | 2,445.9  | 10,473   | 4.3        | 6.0 GiB    | 142,835    |
| `09_screen`          | 349,357,092 → 74,247,278           | 5,321.0  | 18,044   | 3.4        | 37.6 GiB   | 65,657     |
| `10_operators`       | 74,247,278                         | 631.8    | 1,776    | 2.8        | 22.2 GiB   | 117,520    |
| `11_count`，4 種長度 | 74,247,278                         | 4,040.3  | 11,013   | 2.7        | 33.5 GiB   | 18,377     |

每一步的工作量都跟輸入成正比，只有外部排序（`07_dedup`、`09_screen` 的片段分布、`10_operators` 的單位配對表、`11_count`）是排序鍵數的 O(n log n)，記憶體由 `sort -S` 限制。`10_operators` 每種句子最多產生 C(50, 2) = 1,225 對單位；`11_count` 每種長度讀一次輸入。記憶體峰值是行程本身的最高值加上最大子行程的最高值。

### 限制

| 限制                                                                | 量測值                                   |
| ------------------------------------------------------------------- | ---------------------------------------- |
| 斷詞，300 句參考斷詞：詞 F1／邊界 F1                                | 0.836／0.939                             |
| 參考斷詞裡兩個字以上的詞被切得更細                                  | 13.2 %                                   |
| 經營者合併判定正確，隨機 30 個／最大 30 個；錯誤合併只會讓次數變少  | 23／20                                   |
| 抽樣 500 句裡的廣告跟樣板文字                                       | 46 句（9.2 %）                           |
| `data/blocklist.txt` 跟 `data/boilerplate.txt` 是逐一檢查出來的清單 | 11 個單位；341 句完全比對                |
| 實際達到的平行度                                                    | 分配 8 或 16 個核心，平均用到 1.4–4.5 個 |
| 存活的變異                                                          | 9,952 個裡有 1,676 個                    |

### 資料檔

五份清單都算進來源紀錄的雜湊值；有測試確保每份清單裡沒有重複的項目。

- `data/artefacts.txt`：71 個字串，都是簡體逐字轉繁體會留下的錯字（以后、麵對、復雜……）。先從語料庫找出候選，再拿掉在 36.8 萬句臺灣人寫的句子裡出現過的，以及檢查後發現其實是食物詞一部分的（麵包、麵條）。
- `data/spam_lexicon.txt`：37 個色情、賭博、貸款廣告的字串。
- `data/blocklist.txt`：11 個一般規則抓不到的大單位，都抽句子逐一檢查過：十個來自分級 7–10 跟分片 6_2、5_3，一個來自七個分片的預覽版。
- `data/boilerplate.txt`：341 句，完全相同才丟掉：部落格平臺的留言框跟彈出視窗文字、來源跟轉載說明、標題預告。這些句子是從七個分片的預覽版跟完整語料庫裡最多單位共用的短句中，一句一句標出來的。量過的通用規則都分不出它們跟「為什麼會這樣？」這種普通短句。
- `data/corpus_words.txt`：1,862 個兩部辭典都沒收的詞，來自分級 7–10 固定抽樣的 703,325 句：頻率 30 以上、最弱切分點的點互資訊（Church & Hanks, 1989）3 以上、左右兩邊的分支熵（Tanaka-Ishii, 2005）都在 2.0 以上，開頭不是虛詞、數詞或指示詞，結尾不是助詞或量詞，而且不是由辭典詞組成的。

### 指令跟選項

```bash
twpipeline 04_script < sentences.jsonl | twpipeline lexicon > checked.jsonl
twpipeline run --from 07_dedup --to 09_screen --vocabulary vocabulary.json --out corpus < shards.jsonl
twpipeline stages
twpipeline provenance --vocabulary vocabulary.json
twpipeline resources --cores 8 --memory 16G
twpipeline --version
```

`run` 從 `--from` 跑到 `--to`（預設全部），第一步的輸入從 `stdin` 讀，每一步的輸出寫到 `<out>/<stage>.jsonl`（預設 `$TWP_WORK/run`）。步驟名稱可以省略編號（`lexicon` 就是 `05_lexicon`）。`check` 會統一每一行的標點，跑完 twfilter 的所有檢查，用 JSON 印出結果。

`--policy` 設定 `03_segment` 到 `06_evidence` 跟 `check` 用的 twfilter 政策：`corpus`（預設）收 6–60 個漢字、漢字至少占 65 % 的句子；`publishable` 是 6–40 字、至少 70 %，只收常用字表的 4,808 個字，標點從嚴，軟性的用詞標記跟外國主題都不收；`permissive` 不限句型。三個政策的臺灣特徵優勢倍數都是 twfilter 的預設 3.0，可以用 `--evidence-dominance` 改。

| 選項                                                                   | 步驟              | 意思                                                         |
| ---------------------------------------------------------------------- | ----------------- | ------------------------------------------------------------ |
| `--cores N`、`--memory SIZE`、`--ask`                                  | 全部              | [資源](#資源)                                                |
| `--threshold NAME=VALUE`                                               | 01、06、09、10    | 改一個量出來的門檻（[篩選規則](#篩選規則)）                  |
| `--policy NAME`                                                        | 03–06、`check`    | `corpus`、`publishable` 或 `permissive`                      |
| `--evidence-dominance RATIO`                                           | 03–06、`check`    | [臺灣特徵](#臺灣特徵)的門檻（3.0；2.0 是召回率優先的操作點） |
| `--drop`                                                               | 09–10             | 拿掉不合格的紀錄                                             |
| `--source NAME`、`--input PATH`                                        | 01                | 來源轉接器（`hplt`）；讀這個檔案，`.zst` 透過 `zstd -dc`     |
| `--group FIELD`、`--block N`、`--block-tolerance SHARE`                | 06                | 區塊鍵（`doc`）、大小（300）、區塊容許的不合格比例（0.01）   |
| `--vocabulary PATH`、`--vocabulary-sha256 HEX`、`--model PATH`         | 08                | [詞表](#詞表)                                                |
| `--orders LIST`、`--unit token\|char`、`--floor N`、`--once-per FIELD` | 11                | n-gram 長度、單位、門檻、計數鍵                              |
| `--out PATH`                                                           | `run`、08、09、11 | 輸出目錄                                                     |
| `--from STAGE`、`--to STAGE`                                           | `run`             | 第一步跟最後一步                                             |
| `--quiet`                                                              | 全部              | 不在 `stderr` 印量測結果                                     |

### 資源

核心數跟記憶體依序取自 `--cores` 跟 `--memory`（`512M`、`8G`……）、`TWP_CORES` 跟 `TWP_MEMORY`，最後才看機器本身：全部核心、實體記憶體的一半。`--ask` 會問這兩個值；`twpipeline resources` 會印出結果。

各步驟把輸入切成每塊 `memory / 32` 位元組（最多 1 GiB 或 500,000 行；可以用 `TWP_CHUNK_BYTES` 改），每一塊依核心數 fork 工作行程；輸出維持輸入的順序，任何一個工作行程失敗，就帶著它的錯誤訊息停止這一步。`06_evidence` 只在區塊之間切、`09_screen` 只在單位之間切、`11_count` 只在同一個 `--once-per` 值的段落之間切。排序都用 `LC_ALL=C`，`-S` 是 `--memory` 的 80 % 再按比例分，`--parallel` 等於 `--cores`，暫存檔放在 `$TWP_WORK/tmp`，`PATH` 裡有 `zstd` 就壓縮，在 `pipefail` 下執行並檢查結束狀態。`08_tokenize`、`09_screen`、`10_operators`、`11_count` 要讀輸入不只一次，輸入不是一般檔案的話會先複製到 `$TWP_WORK/tmp`。

每一步都會在 `$TWP_WORK/benchmarks.jsonl`（或 `TWP_BENCHMARKS`）加一行 JSON：實際時間、CPU 秒數、平均核心數、記憶體峰值跟這一步自己的計數；沒加 `--quiet` 的話，同一行也會印到 `stderr`。`TWP_WORK` 預設是 twpipeline 目錄旁邊的 `work`，如果是裝好的 gem，就會在 gem 的儲存庫裡面。請自己設定。

### 開發

```bash
bundle install
bundle exec rake
```

CI（`.github/workflows/main.yml`）還會檢查 rubyfmt 0.14.1、shfmt 3.15.0 跟 ShellCheck、Ruff 0.17.7、Prettier 3.9.6，在 Ruby 3.4 跟 4.0（Linux x86-64 跟 arm64、macOS）上跑測試而且不能有 Ruby 警告，再用 strict 模式建兩次 gem，兩次的結果必須每個位元組都一樣。

### 引用

```bibtex
@software{patin_twpipeline,
  title     = {twpipeline: Taiwanese Mandarin corpus pipeline},
  author    = {Patin, Den},
  year      = {2026},
  doi       = {10.5281/zenodo.25193751},
  publisher = {Zenodo},
  url       = {https://github.com/taiwan-corpora/twpipeline}
}
```

`10.5281/zenodo.25193751` 是概念 DOI，永遠指向最新版；各版本的 DOI 列在 [CITATION.cff](CITATION.cff)。用到 n-gram 的數字，請一併引用 [twngrams](https://huggingface.co/datasets/taiwan-corpora/twngrams) 資料集。

### 參考文獻

- Broder, A. Z. (1997). On the resemblance and containment of documents. _Compression and Complexity of SEQUENCES 1997_, 21–29. https://doi.org/10.1109/SEQUEN.1997.666900
- Church, K. W., & Hanks, P. (1989). Word association norms, mutual information, and lexicography. _Proceedings of the 27th Annual Meeting of the ACL_, 76–83. https://doi.org/10.3115/981623.981633
- Deutsch, P. (1996). _GZIP file format specification version 4.3_ (RFC 1952). https://doi.org/10.17487/RFC1952
- Deutsch, P., & Gailly, J.-L. (1996). _ZLIB compressed data format specification version 3.3_ (RFC 1950). https://doi.org/10.17487/RFC1950
- Tanaka-Ishii, K. (2005). Entropy as an indicator of context boundaries: An experiment using a web search engine. _IJCNLP 2005_, LNCS 3651, 93–105. https://doi.org/10.1007/11562214_9
- Viterbi, A. J. (1967). Error bounds for convolutional codes and an asymptotically optimum decoding algorithm. _IEEE Transactions on Information Theory_, 13(2), 260–269. https://doi.org/10.1109/TIT.1967.1054010

由 Den Patin 丁丹旭（<hi@dpat.in>）在臺灣臺北開發與維護。獨立研究者，做語言學跟軟體工程。

### 授權條款

MIT，詳見 [LICENSE](LICENSE)：任何用途都可以用，商業用途也可以，只要保留著作權聲明跟授權條款。`data/` 裡的清單也一樣是 MIT，都是為 twpipeline 整理的；`boilerplate.txt` 引用的是 HPLT 3.0 網頁上原樣出現的簡短介面文字，`corpus_words.txt` 列的是從這份資料量出來的詞形。除此之外，套件裡沒有第三方的內容：

| 用到的                                                       | 授權條款                   | 用法                       |
| ------------------------------------------------------------ | -------------------------- | -------------------------- |
| [twfilter](https://github.com/taiwan-corpora/twfilter)       | MIT、OGDL v1.0、Apache 2.0 | 執行時的相依套件           |
| [public_suffix](https://github.com/weppos/publicsuffix-ruby) | MIT；清單本身是 MPL 2.0    | 執行時的相依套件           |
| [fiddle](https://github.com/ruby/fiddle)                     | Ruby、BSD-2-Clause         | 執行時的相依套件           |
| [json](https://github.com/ruby/json)                         | Ruby                       | 執行時的相依套件           |
| [HPLT 3.0](https://hplt-project.org/datasets/v3.0)           | 資料包裝 CC0 1.0           | 輸入資料，由使用者自己下載 |
| 教育部《國語辭典簡編本》、《重編國語辭典修訂本》             | CC BY-ND 3.0 TW            | 詞表，由使用者在本機建置   |

\* _Taiwanese Mandarin_ (臺灣華語; BCP 47 `cmn-Hant-TW`) denotes the variety of
Mandarin in general use in Taiwan, as produced by its native and near-native
speakers, together with the lexical, phonological and morphosyntactic properties
that distinguish it from the codified standard of the ROC Ministry of Education
(標準國語, Standard Guoyu) and from PRC Putonghua (普通話). The term follows Her
(2009) and the naming of the Corpus of Contemporary Taiwanese Mandarin
(臺灣華語文語料庫, National Academy for Educational Research); much of the phonetic
literature calls the same variety _Taiwan Mandarin_. It is not 臺灣國語, the
Hokkien-accented sociolect of that variety, nor Taiwanese Hokkien (臺語).
Her, One-Soon 何萬順 (2009). 語言與族群認同：從台灣外省族群的母語與台灣華語談起
[Language and group identity: On Taiwan Mainlanders' mother tongues and Taiwan
Mandarin]. _Language and Linguistics_ 10(2), 375–419.
