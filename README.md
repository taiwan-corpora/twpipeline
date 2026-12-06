# twpipeline · 臺灣華語語料庫建置流程

Corpus construction for Taiwanese Mandarin\* (臺灣華語, `cmn-Hant-TW`): nine stages that turn a
web crawl into checked, deduplicated, word-segmented sentences and n-gram count tables. Each stage
reads JSONL on `stdin` and writes JSONL on `stdout`. It built the
[twngrams](https://huggingface.co/datasets/taiwan-corpora/twngrams) dataset.

臺灣華語語料庫的建置流程：九個步驟，把網路爬蟲資料變成檢查過、去掉重複、斷好詞的句子，還有 n-gram
次數表。每個步驟都從 `stdin` 讀 JSONL，再往 `stdout` 寫 JSONL。
[twngrams](https://huggingface.co/datasets/taiwan-corpora/twngrams) 資料集就是用它建出來的。

**English** · [中文](#中文)

## English

The language checks (character inventory, lexical origin, punctuation, sentence shape, Taiwan
evidence) come from [twfilter](https://github.com/taiwan-corpora/twfilter). twpipeline does the
rest: it reads the source, runs the checks in parallel, removes repeated sentences, segments words
and counts n-grams by external sort. One machine, no cluster, no database.

### Install

```bash
gem install twpipeline
```

Ruby 3.4 or later. Runtime dependencies: twfilter 0.2 and fiddle. External
programs: `sort`, `uniq`, `sed`, `awk` and `cut` for counting, `zstd` for `.zst` input.
`09_count` uses GNU `gsort` when it is on the `PATH` and the system `sort` otherwise; `TWP_SORT`
names another.

### Stages

| stage          | does                                                                                                                                                 | adds                                                                                                                                |
| -------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------- |
| `01_ingest`    | Reads HPLT documents and keeps those that pass the [source gate](#source-gate-hplt)                                                                  | `id`, `source`, `url`, `host`, `gate`, `crawl`, `html_lang`, `lang`, `lang_prob`, `doc_score`, `register`, `text`, `ok`, `findings` |
| `02_normalize` | Normalizes punctuation to the Ministry of Education's 《重訂標點符號手冊》                                                                           | `normalized`                                                                                                                        |
| `03_segment`   | Splits each document into sentences and checks their shape: Han character count and share                                                            | one record per sentence: `id` (`<document>#<n>`), `doc`, `index`, `han`                                                             |
| `04_script`    | Checks characters: simplified, outside the Ministry's charts, or forms that conversion from simplified produces and Taiwan does not use (裏, 着, 爲) | `tier`                                                                                                                              |
| `05_lexicon`   | Checks vocabulary: words of China and other regions, written Cantonese, erhua, literary Chinese                                                      | —                                                                                                                                   |
| `06_evidence`  | Judges blocks of up to 300 consecutive sentences of one document                                                                                     | `evidence`                                                                                                                          |
| `07_dedup`     | Keeps the first occurrence of each exact sentence                                                                                                    | —                                                                                                                                   |
| `08_tokenize`  | Segments words by Viterbi over a unigram cost model                                                                                                  | `tokens`                                                                                                                            |
| `09_count`     | Counts n-grams of tokens or characters by external sort                                                                                              | TSV tables                                                                                                                          |

**06_evidence.** A block fails as a whole: with `contaminated_block` when any of its sentences
was already rejected, with `no_taiwan_evidence` when it has fewer than one Taiwan evidence hit
(`TWFilter::Evidence`) per 100 sentences. Blocks follow the `doc` field (`--group`) and hold at
most `--block` sentences (default 300). Rejected sentences reach this stage only if the earlier
stages ran without `--drop`.

**07_dedup.** The fingerprint is SHA-256 of the text, cut to 62 bits. Later copies get the
finding `duplicate`. The summary line also counts the sentence types seen on `--ubiquity` or more
hosts (default 5); those records are not marked.

**08_tokenize.** Needs a vocabulary: `--vocabulary` or `TWP_VOCABULARY` names a JSON file whose
`words` key holds a list of words or an object keyed by word. Before segmenting, the stage
estimates word and character costs from the first 200,000 input lines in two rounds of
re-segmentation. Words are at most 8 characters long; any single character can stand alone. Only
runs of Han characters in U+3400–U+9FFF are segmented; everything else, punctuation included, is
left out of `tokens`.

**09_count.** Writes one `<unit>_<n>gram.tsv` per order in `--orders` (default `1,2,3,4`) to
`--out` (default `$TWP_WORK/counts`). Each row is `count<TAB>n-gram`, most frequent first; rows
below `--floor` (default 1) are left out. Token n-grams are joined with a space. `--unit char`
counts the characters of `text` instead of `tokens`. `--once-per host` counts each n-gram once
per distinct `host` (falling back to `doc`, then `id`) instead of once per occurrence.
`--parts FIELD` writes `count<TAB>n-gram<TAB>part` rows instead, with the floor applied to each
part's count. The stage prints one summary line on `stdout`.

### Records

One JSON object per line. A finding is `{check, code, severity, detail}` with `severity` either
`reject` or `mark`; one `reject` sets `ok: false`. Stages add fields and remove none, with one
exception: `03_segment` turns each document into sentence records that keep only `source`,
`host`, `gate` and `register` from the document.

Rejected records stay in the stream with `ok: false`; `--drop` removes them as the stage writes.
`01_ingest` is the exception: it discards excluded hosts, residue (unless `--residue` names a
file for it) and documents past `--host-cap`.

`07_dedup`, `08_tokenize` and `09_count` do not read `ok`: a rejected record counts as seen, gets
tokens and is counted. Remove rejected records before these stages, as the commands below do.

### Usage

The twngrams tables were built in three steps:

```bash
twpipeline 01_ingest --input cmn_Hant/7_1.jsonl.zst --residue residue.jsonl > kept.jsonl
twpipeline run --from 02_normalize --to 07_dedup --drop --out staged < kept.jsonl
twpipeline run --from 08_tokenize --to 09_count --vocabulary vocabulary.json \
  --orders 1,2,3,4 --floor 40 --once-per host --out ngrams < staged/07_dedup.jsonl
```

`run` executes the stages from `--from` to `--to` (default: all nine) in order, reads the first
stage's input from `stdin` and writes each stage's output to `<out>/<stage>.jsonl` (default
`$TWP_WORK/run`). Within `run`, `--out` is also the directory of the count tables. Staged runs
are faster than a shell pipe of stages, where every stage waits for the slowest one.

```bash
twpipeline 04_script < sentences.jsonl | twpipeline lexicon > checked.jsonl
echo '這個政策有沒有經過評估？' | twpipeline check
twpipeline stages
twpipeline resources --cores 8 --memory 16G
```

A stage can be named without its number (`lexicon` is `05_lexicon`). `check` normalizes the
punctuation of each input line, runs every twfilter check on it and prints the report as JSON.

`--policy` sets the twfilter policy for `03_segment` to `06_evidence` and `check`:

- `corpus` (default): sentences of 6–60 Han characters, at least 65 % of them Han;
- `publishable`: 6–40 Han characters, at least 70 % Han, only the 4,808 characters of the
  常用 chart, strict punctuation, and soft lexical markers and foreign topics rejected;
- `permissive`: no shape limits.

| option                                                                                  | stages         | meaning                                                                |
| --------------------------------------------------------------------------------------- | -------------- | ---------------------------------------------------------------------- |
| `--cores N`, `--memory SIZE`, `--ask`                                                   | all            | [resources](#resources)                                                |
| `--policy NAME`                                                                         | 03–06, `check` | `corpus`, `publishable` or `permissive`                                |
| `--drop`                                                                                | 02–08          | remove rejected records instead of marking them                        |
| `--source NAME`                                                                         | 01             | source adapter; `hplt` is the only one                                 |
| `--input PATH`                                                                          | 01             | read this file instead of `stdin`; `.zst` is read through `zstd -dc`   |
| `--residue PATH`                                                                        | 01             | write the documents that failed the gate to this file                  |
| `--allowlist PATH`                                                                      | 01             | hosts admitted by name, one per line                                   |
| `--host-cap N`                                                                          | 01             | at most N documents per host, counted in input order, residue included |
| `--group FIELD`, `--block N`                                                            | 06             | block key (default `doc`) and size (default 300)                       |
| `--ubiquity N`                                                                          | 07             | host count that makes a type boilerplate in the summary (default 5)    |
| `--vocabulary PATH`                                                                     | 08             | segmentation vocabulary (required)                                     |
| `--orders LIST`, `--unit token\|char`, `--floor N`, `--once-per FIELD`, `--parts FIELD` | 09             | see [09_count](#stages)                                                |
| `--out PATH`                                                                            | `run`, 09      | output directory                                                       |
| `--from STAGE`, `--to STAGE`                                                            | `run`          | first and last stage                                                   |
| `--quiet`                                                                               | all            | no measurement line on `stderr`                                        |

### Source gate (HPLT)

`01_ingest` reads HPLT JSONL. The host is the hostname of the `u` field without a leading `www.`.
The first rule that matches decides:

1. no host, or a host under `.cn`, `.hk`, `.mo`, `.sg` or `.my`: discarded;
2. a host under `.tw`: kept, `gate: "tld"`;
3. a host listed in the `--allowlist` file: kept, `gate: "allowlist"`;
4. an `html_lang` tag `zh-TW` or `zh-Hant-TW`, in any case: kept, `gate: "html_lang"`
   (`zh_TW` and plain `zh-Hant` do not match);
5. anything else: residue, `gate: "residue"`.

`register` is the HPLT web-register label with the highest score, `doc_score` the mean of
`doc_scores`. `data/hplt/taiwan_domains.txt` is an empty allowlist.
`data/hplt/taiwan_domains.candidates.txt` lists 300 hosts that passed automatic checks and were
left out, most of them localized product pages of international vendors;
[data/hplt/README.md](data/hplt/README.md) explains how they were chosen.

### Resources

Cores and memory come from `--cores` and `--memory` (`512M`, `8G`, …), then `TWP_CORES` and
`TWP_MEMORY`, then the machine: all cores and half of physical memory. `--ask` prompts for both;
`twpipeline resources` prints the result.

Stages 02–05 and 08 read their input in chunks of `memory / 32` bytes (at most 1 GiB; override
with `TWP_CHUNK_BYTES`) and fork one worker per core for each chunk; output keeps the input
order. `06_evidence` forks per 20,000 blocks. `01_ingest`, `07_dedup` and `09_count` run in one
process; `07_dedup` keeps a fingerprint and up to `--ubiquity` hosts per sentence type in memory.

`09_count` runs `sort` with `LC_ALL=C`, `-S` at 80 % of `--memory`, `--parallel` at `--cores`
and temporary files in `$TWP_WORK/tmp`. It runs one sort pipeline per order at the same time,
each with two sorts, so its peak memory can reach several times `--memory`: give this stage a
smaller `--memory`, or count one order at a time.

Every stage appends one JSON line to `$TWP_WORK/benchmarks.jsonl` (or `TWP_BENCHMARKS`): wall
time, CPU seconds, mean cores used, peak resident size and the stage's own counters. The same
line goes to `stderr` unless `--quiet`. Peak resident size comes from `getrusage(2)`: the
process's own high-water mark since it started plus that of its largest child.

`TWP_WORK` defaults to a `work` directory beside the twpipeline directory, which for an installed
gem is inside the gem repository. Set it.

### Counting once per host

Web text repeats templates below the sentence level, so a phrase can recur in thousands of
sentences that all differ and that deduplication keeps. `--once-per host` counts how many sites
use an n-gram, not how many times it was published. In the twngrams build it moved 貸款 from
rank 7 to rank 1,299 among single words (see the
[dataset card](https://huggingface.co/datasets/taiwan-corpora/twngrams)). Occurrence counting
stays the default: in edited text such as statutes or news, repetition is evidence.

### Development

```bash
bundle install
bundle exec rake
```

Runs RSpec and `rbs -I sig validate`. The specs carry no corpus data; the counting specs need
`sort`.

Developed and maintained in Taipei, Taiwan by Den Patin 丁丹旭 (<hi@dpat.in>), independent researcher, linguist and software engineer.

### License

MIT; see [LICENSE](LICENSE).

## 中文

用字、詞彙來源、標點、句子形狀跟臺灣特徵詞這些語言判斷，都交給
[twfilter](https://github.com/taiwan-corpora/twfilter)。twpipeline 負責其他的工作：讀來源資料、平行
執行這些檢查、去掉重複的句子、斷詞，再用外部排序算 n-gram 的次數。一台機器就能跑，不需要叢集，也不用
資料庫。

### 安裝

```bash
gem install twpipeline
```

需要 Ruby 3.4 以上。相依套件是 twfilter 0.2 跟 fiddle。另外會用到幾個外部程式：計數要
`sort`、`uniq`、`sed`、`awk`、`cut`，讀 `.zst` 檔要 `zstd`。`09_count` 在 `PATH` 裡找得到 GNU 的
`gsort` 就用它，找不到就用系統的 `sort`；也可以用 `TWP_SORT` 指定別的程式。

### 九個步驟

| 步驟           | 做什麼                                                                               | 新增的欄位                                                                                                                          |
| -------------- | ------------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------- |
| `01_ingest`    | 讀 HPLT 文件，只留下通過[來源篩選](#來源篩選hplt)的                                  | `id`、`source`、`url`、`host`、`gate`、`crawl`、`html_lang`、`lang`、`lang_prob`、`doc_score`、`register`、`text`、`ok`、`findings` |
| `02_normalize` | 照教育部《重訂標點符號手冊》統一標點                                                 | `normalized`                                                                                                                        |
| `03_segment`   | 把文件切成句子，檢查句子的形狀：漢字數跟漢字比例                                     | 一個句子一筆紀錄：`id`（`<文件>#<n>`）、`doc`、`index`、`han`                                                                       |
| `04_script`    | 檢查用字：簡體字、教育部字表以外的字，還有簡轉繁常出現、臺灣不用的寫法（裏、着、爲） | `tier`                                                                                                                              |
| `05_lexicon`   | 檢查用詞：中國跟其他地區的用語、粵語書面語、兒化、文言                               | —                                                                                                                                   |
| `06_evidence`  | 把同一篇文件裡最多 300 個連續的句子當成一個區塊來判斷                                | `evidence`                                                                                                                          |
| `07_dedup`     | 完全相同的句子只留第一次出現的                                                       | —                                                                                                                                   |
| `08_tokenize`  | 用 unigram 成本模型跟 Viterbi 演算法斷詞                                             | `tokens`                                                                                                                            |
| `09_count`     | 用外部排序算詞或字的 n-gram 次數                                                     | TSV 表                                                                                                                              |

**06_evidence**：區塊是整個一起過或一起不過。區塊裡只要有一個句子已經被判不合格，整個區塊就是
`contaminated_block`；每 100 個句子找不到 1 個臺灣特徵詞（`TWFilter::Evidence`），就是
`no_taiwan_evidence`。區塊依 `doc` 欄位來分（`--group`），最多 `--block` 個句子（預設 300）。前面的
步驟要是用了 `--drop`，不合格的句子早就拿掉了，這一步就看不到。

**07_dedup**：指紋是句子的 SHA-256 取 62 位元。後面再出現的相同句子會加上 `duplicate`。摘要那一行
也會算出有幾種句子出現在 `--ubiquity` 個以上（預設 5 個）不同的網站，但不會在這些紀錄上做記號。

**08_tokenize**：要先準備詞表。用 `--vocabulary` 或 `TWP_VOCABULARY` 指定一個 JSON 檔，裡面的
`words` 可以是詞的陣列，也可以是用詞當鍵的物件。斷詞前，會先拿輸入的前 200,000 行重新斷兩輪，估出每個
詞跟每個字的成本。詞最長 8 個字，任何一個字都可以自己成詞。只有 U+3400–U+9FFF 範圍裡連續的漢字會拿去
斷詞，其他東西（包括標點）都不會出現在 `tokens` 裡。

**09_count**：`--orders`（預設 `1,2,3,4`）的每一個長度各寫一個 `<unit>_<n>gram.tsv` 到 `--out`
（預設 `$TWP_WORK/counts`）。每一行是 `次數<TAB>n-gram`，次數多的排前面，低於 `--floor`（預設 1）的
不寫。詞的 n-gram 用空格連起來。`--unit char` 改算 `text` 裡的字，不算 `tokens`。`--once-per host`
讓每個 n-gram 在同一個 `host` 只算一次（沒有這個欄位就看 `doc`，再沒有就看 `id`），而不是出現幾次算幾
次。`--parts FIELD` 會改寫成 `次數<TAB>n-gram<TAB>分組` 的格式，門檻套用在每個分組自己的次數上。這一步
在 `stdout` 只輸出一行摘要。

### 紀錄格式

每行一個 JSON 物件。finding 的格式是 `{check, code, severity, detail}`，`severity` 是 `reject` 或
`mark`；只要有一個 `reject`，`ok` 就是 `false`。每個步驟都只加欄位、不刪欄位，只有一個例外：
`03_segment` 把一篇文件拆成好幾筆句子紀錄，從文件只帶過來 `source`、`host`、`gate` 跟 `register`。

不合格的紀錄會留在資料裡，標成 `ok: false`；加上 `--drop`，那一步寫出資料時就直接拿掉。`01_ingest`
例外：被排除的網域、沒通過篩選的文件（除非用 `--residue` 另外存一個檔），還有超過 `--host-cap` 的文
件，都會直接丟掉。

`07_dedup`、`08_tokenize` 跟 `09_count` 不看 `ok`：不合格的紀錄一樣算「看過」、一樣斷詞、一樣算進次
數。所以在跑這三步以前，要先把不合格的紀錄拿掉，像下面的指令這樣。

### 用法

twngrams 的次數表是分三段建出來的：

```bash
twpipeline 01_ingest --input cmn_Hant/7_1.jsonl.zst --residue residue.jsonl > kept.jsonl
twpipeline run --from 02_normalize --to 07_dedup --drop --out staged < kept.jsonl
twpipeline run --from 08_tokenize --to 09_count --vocabulary vocabulary.json \
  --orders 1,2,3,4 --floor 40 --once-per host --out ngrams < staged/07_dedup.jsonl
```

`run` 會依序執行 `--from` 到 `--to` 的步驟（預設九個全跑），第一步從 `stdin` 讀，每一步的輸出寫到
`<out>/<步驟>.jsonl`（預設 `$TWP_WORK/run`）。在 `run` 裡，次數表也寫到 `--out` 這個目錄。這樣分段跑
比用 shell 管線把步驟串起來快，因為串起來的話，每一步都要等最慢的那一步。

```bash
twpipeline 04_script < sentences.jsonl | twpipeline lexicon > checked.jsonl
echo '這個政策有沒有經過評估？' | twpipeline check
twpipeline stages
twpipeline resources --cores 8 --memory 16G
```

步驟名稱可以不寫編號（`lexicon` 就是 `05_lexicon`）。`check` 會先統一每一行的標點，再跑 twfilter 的
全部檢查，把結果用 JSON 印出來。

`--policy` 設定 `03_segment` 到 `06_evidence` 跟 `check` 用的 twfilter 標準：

- `corpus`（預設）：句子有 6–60 個漢字，漢字至少占 65 %；
- `publishable`：6–40 個漢字，漢字至少占 70 %，只能用常用字表的 4,808 個字，標點要完全合乎規範，
  另外也會把有爭議的詞跟外地主題判成不合格；
- `permissive`：不限制句子形狀。

| 選項                                                                                    | 步驟           | 說明                                                  |
| --------------------------------------------------------------------------------------- | -------------- | ----------------------------------------------------- |
| `--cores N`、`--memory SIZE`、`--ask`                                                   | 全部           | 見[運算資源](#運算資源)                               |
| `--policy NAME`                                                                         | 03–06、`check` | `corpus`、`publishable` 或 `permissive`               |
| `--drop`                                                                                | 02–08          | 直接拿掉不合格的紀錄，不只做記號                      |
| `--source NAME`                                                                         | 01             | 來源轉接器；目前只有 `hplt`                           |
| `--input PATH`                                                                          | 01             | 改讀這個檔，不讀 `stdin`；`.zst` 會透過 `zstd -dc` 讀 |
| `--residue PATH`                                                                        | 01             | 沒通過篩選的文件寫到這個檔                            |
| `--allowlist PATH`                                                                      | 01             | 直接放行的網站，一行一個                              |
| `--host-cap N`                                                                          | 01             | 每個網站最多 N 篇，依輸入順序計算，沒通過篩選的也算   |
| `--group FIELD`、`--block N`                                                            | 06             | 區塊依哪個欄位分（預設 `doc`）跟區塊大小（預設 300）  |
| `--ubiquity N`                                                                          | 07             | 摘要裡出現在幾個網站以上就算樣板句（預設 5）          |
| `--vocabulary PATH`                                                                     | 08             | 斷詞用的詞表（必填）                                  |
| `--orders LIST`、`--unit token\|char`、`--floor N`、`--once-per FIELD`、`--parts FIELD` | 09             | 見 [09_count](#九個步驟)                              |
| `--out PATH`                                                                            | `run`、09      | 輸出目錄                                              |
| `--from STAGE`、`--to STAGE`                                                            | `run`          | 第一步跟最後一步                                      |
| `--quiet`                                                                               | 全部           | 不在 `stderr` 輸出量測結果                            |

### 來源篩選（HPLT）

`01_ingest` 讀 HPLT 的 JSONL。網站（host）取 `u` 欄位網址的主機名稱，去掉開頭的 `www.`。由上往下，
第一條符合的規則決定結果：

1. 沒有主機名稱，或是 `.cn`、`.hk`、`.mo`、`.sg`、`.my` 底下的網站：丟掉；
2. `.tw` 底下的網站：留下，`gate: "tld"`；
3. 列在 `--allowlist` 檔裡的網站：留下，`gate: "allowlist"`；
4. `html_lang` 有 `zh-TW` 或 `zh-Hant-TW`（不分大小寫）：留下，`gate: "html_lang"`（`zh_TW` 跟單獨的
   `zh-Hant` 不算）；
5. 其他：沒通過篩選，`gate: "residue"`。

`register` 是 HPLT 網頁類型分數最高的標籤，`doc_score` 是 `doc_scores` 的平均。
`data/hplt/taiwan_domains.txt` 是空的放行清單。`data/hplt/taiwan_domains.candidates.txt` 列了 300 個
通過自動檢查、但最後沒有採用的網站，大多是國際廠商的在地化產品頁；怎麼挑出來的，寫在
[data/hplt/README.md](data/hplt/README.md)。

### 運算資源

核心數跟記憶體依序看 `--cores`、`--memory`（`512M`、`8G`……），再看 `TWP_CORES`、`TWP_MEMORY`，都沒
有就用整台機器：全部的核心、一半的實體記憶體。`--ask` 會互動詢問這兩個值；`twpipeline resources` 會印
出最後的設定。

02–05 跟 08 這幾步會把輸入切成每塊 `memory / 32` 位元組（最多 1 GiB，可以用 `TWP_CHUNK_BYTES` 改），
每一塊都 fork 出跟核心數一樣多的 worker 來處理；輸出順序跟輸入一樣。`06_evidence` 每 20,000 個區塊
fork 一次。`01_ingest`、`07_dedup` 跟 `09_count` 都在單一行程裡跑；`07_dedup` 會在記憶體裡替每一種句子
記一個指紋，跟最多 `--ubiquity` 個網站。

`09_count` 執行 `sort` 時用 `LC_ALL=C`，`-S` 設成 `--memory` 的 80 %，`--parallel` 設成 `--cores`，
暫存檔放在 `$TWP_WORK/tmp`。每個 n-gram 長度各有一條排序管線同時在跑，每條裡有兩個 `sort`，所以這一步
用到的記憶體可能是 `--memory` 的好幾倍：跑這一步時把 `--memory` 設小一點，或是一次只算一個長度。

每一步都會在 `$TWP_WORK/benchmarks.jsonl`（或 `TWP_BENCHMARKS`）加一行 JSON：實際耗時、CPU 秒數、平均
用了幾個核心、記憶體用量高峰，還有這一步自己的計數。沒加 `--quiet` 的話，同一行也會印到 `stderr`。記
憶體高峰來自 `getrusage(2)`：是這個行程從啟動以來自己的最高值，加上用量最大的子行程的最高值。

`TWP_WORK` 預設是 twpipeline 目錄旁邊的 `work` 目錄；如果是裝好的 gem，這個位置會在 gem 的安裝目錄裡。
請自己設定。

### 每個網站只算一次

網路文字的樣板常常比一句話還短，同一個片語可能出現在幾千個彼此都不一樣的句子裡，去掉重複也拿不掉。
`--once-per host` 算的是有幾個網站用了這個 n-gram，不是它被發布了幾次。在 twngrams 裡，「貸款」在單詞
排名從第 7 名掉到第 1,299 名（見[資料集說明](https://huggingface.co/datasets/taiwan-corpora/twngrams)）。
預設還是照出現次數算：法規、新聞這類編輯過的文字，重複出現本身就是證據。

### 開發

```bash
bundle install
bundle exec rake
```

會跑 RSpec 跟 `rbs -I sig validate`。測試不含任何語料；計數的測試需要 `sort`。

由 Den Patin 丁丹旭（<hi@dpat.in>）在臺灣臺北開發與維護。獨立研究者，做語言學跟軟體工程。

### 授權條款

MIT，詳見 [LICENSE](LICENSE)。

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
