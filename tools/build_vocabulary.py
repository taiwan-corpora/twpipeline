#!/usr/bin/env python3
# /// script
# requires-python = ">=3.12"
# dependencies = []
# ///
import argparse
import hashlib
import io
import json
import re
import sys
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path

if sys.version_info < (3, 12):
    sys.exit("build_vocabulary.py needs Python 3.12 or later")

SHEET = "{http://schemas.openxmlformats.org/spreadsheetml/2006/main}"
HEADWORD_COLUMNS = {"字詞名", "字詞名稱", "詞條名稱"}
HEADWORD = re.compile("^[\u3400-\u9fff]{2,8}$")
NUMERALS = set("一二三四五六七八九十兩幾每這那哪")
CLASSIFIERS = set(
    "個次天年件位種隻條張本家份部輛台臺杯碗塊片場名頭顆粒支枝把間層句段篇首套對雙群批項回趟週周歲分秒元斤人樣"
)
KEPT = {
    "這個",
    "那個",
    "哪個",
    "這些",
    "那些",
    "哪些",
    "這樣",
    "那樣",
    "這種",
    "那種",
    "這次",
    "那次",
    "這裡",
    "那裡",
    "這邊",
    "那邊",
    "這篇",
    "這條",
    "這款",
    "那段",
    "這部",
    "這份",
    "這套",
    "這隻",
    "這家",
    "每天",
    "每年",
    "每次",
    "每人",
    "每日",
    "一下",
    "一些",
    "一樣",
    "一點",
    "九份",
}
CORPUS_WORDS = Path(__file__).resolve().parent.parent / "data" / "corpus_words.txt"


def workbook(path):
    archive = zipfile.ZipFile(path)
    if path.suffix == ".zip":
        return zipfile.ZipFile(io.BytesIO(archive.read(path.stem + ".xlsx")))
    return archive


def rows(path):
    book = workbook(path)
    strings = []
    if "xl/sharedStrings.xml" in book.namelist():
        for _, element in ET.iterparse(book.open("xl/sharedStrings.xml")):
            if element.tag == SHEET + "si":
                strings.append(
                    "".join(text.text or "" for text in element.iter(SHEET + "t"))
                )
                element.clear()
    for _, element in ET.iterparse(book.open("xl/worksheets/sheet1.xml")):
        if element.tag != SHEET + "row":
            continue
        row = {}
        for cell in element.findall(SHEET + "c"):
            column = re.match(r"[A-Z]+", cell.get("r")).group(0)
            kind = cell.get("t")
            value = cell.find(SHEET + "v")
            if kind == "s" and value is not None:
                row[column] = strings[int(value.text)]
            elif kind == "inlineStr":
                row[column] = "".join(
                    text.text or "" for text in cell.iter(SHEET + "t")
                )
            elif value is not None:
                row[column] = value.text
        yield row
        element.clear()


def headwords(path):
    table = rows(path)
    header = next(table)
    columns = [column for column, name in header.items() if name in HEADWORD_COLUMNS]
    if len(columns) != 1:
        sys.exit(f"{path}: no headword column among {sorted(header.values())}")
    return {row.get(columns[0], "") for row in table}


def numeral_classifier(word):
    return (
        len(word) == 2
        and word[0] in NUMERALS
        and word[1] in CLASSIFIERS
        and word not in KEPT
    )


def vocabulary(concised, revised):
    base = {
        word
        for word in headwords(concised) | headwords(revised)
        if HEADWORD.match(word)
    }
    variants = {word.replace("臺", "台") for word in base if "臺" in word}
    corpus = set(CORPUS_WORDS.read_text(encoding="utf-8").split())
    return sorted(
        word for word in base | variants | corpus if not numeral_classifier(word)
    )


def main():
    parser = argparse.ArgumentParser(
        description="Build the twpipeline segmentation vocabulary from the Ministry of Education's "
        "國語辭典簡編本 and 重編國語辭典修訂本 spreadsheets (.xlsx, or the .zip they are published in)."
    )
    parser.add_argument("concised", type=Path)
    parser.add_argument("revised", type=Path)
    arguments = parser.parse_args()

    words = vocabulary(arguments.concised, arguments.revised)
    json.dump({"words": words}, sys.stdout, ensure_ascii=False)
    digest = hashlib.sha256("\n".join(words).encode()).hexdigest()
    print(f"{len(words)} words, SHA-256 {digest}", file=sys.stderr)


if __name__ == "__main__":
    main()
