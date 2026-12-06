# Benchmarks

All figures were measured on a single machine: **MacBook Pro 16" (2026), Apple M5 Max,
18 cores (6 Super + 12 Performance per `hw.perflevel`), 128 GB unified memory, 2 TB NVMe**.
No cluster, no accelerator, no external service.

Wall time, CPU seconds and peak resident size are recorded by every stage into
`work/benchmarks.jsonl` via `getrusage(2)`; `cores` is CPU seconds divided by wall
seconds, i.e. the mean parallelism actually achieved. Volumes are record counts, never
the records themselves: this file carries no corpus material and no source text, so it
is publishable regardless of the license of the material measured.

## 01_ingest

| label     | wall s | cpu s | cores | peak RSS | in  | out       |
| --------- | ------ | ----- | ----- | -------- | --- | --------- |
| 01_ingest | 5.0    | 6     | 1.2   | 0.2 GB   | —   | 27 020    |
| 01_ingest | 66.3   | 74    | 1.1   | 0.4 GB   | —   | 403 859   |
| 01_ingest | 292.2  | 350   | 1.2   | 0.4 GB   | —   | 1 568 104 |

## regression

| label                       | wall s | cpu s | cores | peak RSS | in      | out     |
| --------------------------- | ------ | ----- | ----- | -------- | ------- | ------- |
| regression:common_voice     | 4.7    | 56    | 11.8  | 0.4 GB   | 16 766  | 16 766  |
| regression:ly_gov           | 33.1   | 395   | 11.9  | 0.5 GB   | 120 569 | 120 569 |
| regression:moe_concised     | 10.7   | 128   | 11.9  | 0.5 GB   | 38 826  | 38 826  |
| regression:moj_law          | 28.2   | 337   | 12.0  | 0.5 GB   | 102 090 | 102 090 |
| regression:naer_tbcl        | 0.8    | 9     | 11.7  | 0.5 GB   | 2 380   | 2 380   |
| regression:ntpc_press       | 9.5    | 113   | 11.9  | 0.5 GB   | 33 870  | 33 870  |
| regression:opensubtitles    | 82.3   | 983   | 11.9  | 0.5 GB   | 300 000 | 300 000 |
| regression:ptt_gossip       | 13.8   | 164   | 11.9  | 0.5 GB   | 49 775  | 49 775  |
| regression:ted_talks        | 19.3   | 230   | 12.0  | 0.5 GB   | 69 000  | 69 000  |
| regression:tte_news         | 11.7   | 140   | 11.9  | 0.5 GB   | 41 000  | 41 000  |
| regression:vocus_prose      | 4.6    | 55    | 11.8  | 0.5 GB   | 16 124  | 16 124  |
| regression:wikipedia_tw     | 7.0    | 84    | 11.9  | 0.5 GB   | 24 527  | 24 527  |
| regression:wikisource_tw    | 0.9    | 10    | 11.6  | 0.5 GB   | 2 624   | 2 624   |
| regression:wikivoyage       | 4.1    | 48    | 11.8  | 0.5 GB   | 14 084  | 14 084  |
| regression:youtube_comments | 43.6   | 520   | 11.9  | 0.5 GB   | 156 105 | 156 105 |
| regression:common_voice     | 3.7    | 58    | 15.8  | 0.4 GB   | 16 766  | 16 766  |
| regression:ly_gov           | 26.4   | 419   | 15.9  | 0.5 GB   | 120 569 | 120 569 |
| regression:moe_concised     | 8.7    | 138   | 15.8  | 0.5 GB   | 38 826  | 38 826  |
| regression:moj_law          | 36.3   | 334   | 9.2   | 0.5 GB   | 102 090 | 102 090 |
| regression:naer_tbcl        | 1.1    | 10    | 8.7   | 0.5 GB   | 2 380   | 2 380   |
| regression:ntpc_press       | 13.2   | 114   | 8.6   | 0.5 GB   | 33 870  | 33 870  |
| regression:opensubtitles    | 104.8  | 1093  | 10.4  | 0.5 GB   | 300 000 | 300 000 |
| regression:ptt_gossip       | 21.9   | 192   | 8.7   | 0.5 GB   | 49 775  | 49 775  |
| regression:ted_talks        | 30.7   | 269   | 8.8   | 0.5 GB   | 69 000  | 69 000  |
| regression:tte_news         | 18.5   | 162   | 8.8   | 0.5 GB   | 41 000  | 41 000  |
| regression:vocus_prose      | 7.4    | 65    | 8.8   | 0.5 GB   | 16 124  | 16 124  |
| regression:wikipedia_tw     | 11.3   | 99    | 8.7   | 0.5 GB   | 24 527  | 24 527  |
| regression:wikisource_tw    | 1.3    | 12    | 9.0   | 0.5 GB   | 2 624   | 2 624   |
| regression:wikivoyage       | 6.5    | 57    | 8.8   | 0.5 GB   | 14 084  | 14 084  |
| regression:youtube_comments | 69.3   | 607   | 8.8   | 0.5 GB   | 156 105 | 156 105 |

## 02_normalize

| label        | wall s | cpu s | cores | peak RSS | in        | out       |
| ------------ | ------ | ----- | ----- | -------- | --------- | --------- |
| 02_normalize | 85.8   | 565   | 6.6   | 10.9 GB  | 279 198   | 279 198   |
| 02_normalize | 108.4  | 610   | 5.6   | 5.8 GB   | 279 198   | 279 198   |
| 02_normalize | 59.7   | 567   | 9.5   | 5.8 GB   | 279 198   | 279 198   |
| 02_normalize | 2754.2 | 3165  | 1.2   | 4.3 GB   | 2 001 161 | 2 001 161 |
| 02_normalize | 0.6    | 3     | 5.1   | 0.2 GB   | 2 000     | 2 000     |
| 02_normalize | 364.0  | 2855  | 7.8   | 11.6 GB  | 2 001 161 | 2 001 161 |

## 03_segment

| label      | wall s | cpu s | cores | peak RSS | in        | out        |
| ---------- | ------ | ----- | ----- | -------- | --------- | ---------- |
| 03_segment | 43.7   | 375   | 8.6   | 6.9 GB   | 279 198   | 6 676 149  |
| 03_segment | 2784.0 | 1842  | 0.7   | 3.8 GB   | 2 001 161 | 37 720 129 |
| 03_segment | 0.4    | 2     | 4.8   | 0.1 GB   | 2 000     | 33 836     |
| 03_segment | 274.9  | 1965  | 7.2   | 8.3 GB   | 2 001 161 | 37 772 352 |

## 04_script

| label     | wall s | cpu s | cores | peak RSS | in         | out        |
| --------- | ------ | ----- | ----- | -------- | ---------- | ---------- |
| 04_script | 32.5   | 267   | 8.2   | 7.3 GB   | 6 676 149  | 6 635 795  |
| 04_script | 2804.7 | 1234  | 0.4   | 4.5 GB   | 37 720 129 | 37 071 890 |
| 04_script | 0.2    | 1     | 5.5   | 0.1 GB   | 33 836     | 33 142     |
| 04_script | 224.5  | 1620  | 7.2   | 4.7 GB   | 37 772 352 | 37 122 017 |

## 05_lexicon

| label      | wall s | cpu s | cores | peak RSS | in         | out        |
| ---------- | ------ | ----- | ----- | -------- | ---------- | ---------- |
| 05_lexicon | 55.0   | 598   | 10.9  | 7.3 GB   | 6 635 795  | 6 444 696  |
| 05_lexicon | 2807.3 | 2917  | 1.0   | 4.4 GB   | 37 071 890 | 36 053 458 |
| 05_lexicon | 0.3    | 2     | 6.3   | 0.1 GB   | 33 142     | 32 347     |
| 05_lexicon | 311.9  | 2727  | 8.7   | 4.8 GB   | 37 122 017 | 36 455 533 |

## 06_evidence

| label       | wall s | cpu s | cores | peak RSS | in  | out        |
| ----------- | ------ | ----- | ----- | -------- | --- | ---------- |
| 06_evidence | 81.2   | 81    | 1.0   | 7.3 GB   | —   | 6 085 993  |
| 06_evidence | 2807.3 | 497   | 0.2   | 0.1 GB   | —   | 31 464 306 |
| 06_evidence | 0.2    | 1     | 2.5   | 0.2 GB   | —   | 23 015     |
| 06_evidence | 318.7  | 922   | 2.9   | 4.8 GB   | —   | 29 089 952 |

## 07_dedup

| label    | wall s | cpu s | cores | peak RSS | in         | out        |
| -------- | ------ | ----- | ----- | -------- | ---------- | ---------- |
| 07_dedup | 17.7   | 18    | 1.0   | 7.3 GB   | 6 085 993  | 1 762 530  |
| 07_dedup | 2809.6 | 170   | 0.1   | 3.6 GB   | 31 464 306 | 14 213 775 |
| 07_dedup | 0.1    | 0     | 1.0   | 0.1 GB   | 23 015     | 16 782     |
| 07_dedup | 141.4  | 141   | 1.0   | 3.2 GB   | 29 089 952 | 12 339 761 |

## hplt

| label          | wall s | cpu s | cores | peak RSS | in        | out |
| -------------- | ------ | ----- | ----- | -------- | --------- | --- |
| hplt:allowlist | 447.3  | 2215  | 5.0   | 4.2 GB   | 1 927 814 | —   |
| hplt:allowlist | 596.3  | 2091  | 3.5   | 4.4 GB   | 1 927 814 | —   |

## 08_tokenize

| label       | wall s | cpu s | cores | peak RSS | in         | out        |
| ----------- | ------ | ----- | ----- | -------- | ---------- | ---------- |
| 08_tokenize | 5374.6 | 1116  | 0.2   | 4.5 GB   | 14 213 775 | 14 213 775 |
| 08_tokenize | 164.7  | 1090  | 6.6   | 5.4 GB   | 14 213 775 | 14 213 775 |
| 08_tokenize | 4.7    | 3     | 0.6   | 0.1 GB   | 16 782     | 16 782     |
| 08_tokenize | 4625.1 | 1020  | 0.2   | 4.5 GB   | 12 339 761 | 12 339 761 |

## 09_count

| label    | wall s | cpu s | cores | peak RSS | in         | out |
| -------- | ------ | ----- | ----- | -------- | ---------- | --- |
| 09_count | 5556.0 | 10132 | 1.8   | 19.0 GB  | 14 213 775 | —   |
| 09_count | 5521.3 | 10396 | 1.9   | 20.0 GB  | 14 213 775 | —   |
| 09_count | 13.8   | 23    | 1.7   | 0.5 GB   | 200 000    | —   |
| 09_count | 15.4   | 28    | 1.8   | 0.6 GB   | 200 000    | —   |
| 09_count | 5706.7 | 10823 | 1.9   | 17.6 GB  | 14 213 775 | —   |
| 09_count | 4.9    | 5     | 1.1   | 0.1 GB   | 16 782     | —   |
| 09_count | 5012.7 | 9296  | 1.8   | 44.6 GB  | 12 339 761 | —   |

## audit

| label        | wall s | cpu s | cores | peak RSS | in  | out |
| ------------ | ------ | ----- | ----- | -------- | --- | --- |
| audit:realia | 20.8   | 36    | 1.7   | 3.3 GB   | —   | —   |
