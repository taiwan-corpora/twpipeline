# HPLT gate data

`taiwan_domains.txt` — the curated allowlist read by `01_ingest --allowlist`.
**Empty by default, and that is deliberate.**

`taiwan_domains.candidates.txt` — 300 hosts derived automatically from the
1 927 814 documents that failed both the `.tw` and the `html_lang` gates in HPLT
3.0 `cmn_Hant` bins 7–10. A host qualified on: ≥ 5 documents sampled, zero
origin-filter rejections, and ≥ 1.0 Taiwan evidence per 100 han characters.

The list is published as _candidates_, not as an allowlist, because its
precision is poor for the intended purpose. Ranked by evidence density, the top
of the list is `downloadcenter.intel.com`, `powerapps.microsoft.com`,
`developer.microsoft.com`, `dvdvideosoft.com`, `veed.io` — localized zh-TW
product pages. They pass every origin test because localization vendors use
correct Taiwanese IT vocabulary, but they are `production: translated`, not
native Taiwanese Mandarin. Admitting them would reintroduce exactly the
translationese the provenance axes exist to exclude.

The 300 hosts would have added 2 812 of 859 049 sampled documents — 0.3 % more
volume for a measurable loss of precision. Curate by hand from the candidates
file, or leave the allowlist empty.

`tools/hplt_allowlist.rb` writes the full evidence table for every host
examined — documents, han characters, evidence per 100 han, rejection rate — to
`work/hplt/allowlist_report.tsv`.
