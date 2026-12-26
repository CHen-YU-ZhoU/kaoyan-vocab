#!/usr/bin/env python3
"""Extract Sheet '精简版' from data/英语_勘误版-v2.xlsx into kaoyan_vocab/assets/vocab_compact.json."""

import json
import re
from pathlib import Path
import openpyxl


def main() -> None:
    root = Path(__file__).resolve().parent.parent
    xlsx_path = root / "data" / "英语_勘误版-v2.xlsx"
    mnemonics_path = root / "data" / "mnemonics.json"
    examples_path = root / "data" / "examples.json"
    out_path = root / "kaoyan_vocab" / "assets" / "vocab_compact.json"
    out_path.parent.mkdir(parents=True, exist_ok=True)

    mnemonics: dict[str, str] = {}
    if mnemonics_path.exists():
        raw_mn = json.loads(mnemonics_path.read_text(encoding="utf-8"))
        if isinstance(raw_mn, dict):
            mnemonics = {
                str(k).strip().lower(): str(v).strip()
                for k, v in raw_mn.items()
                if str(v).strip()
            }

    examples: dict[str, dict[str, str]] = {}
    if examples_path.exists():
        raw_ex = json.loads(examples_path.read_text(encoding="utf-8"))
        if isinstance(raw_ex, dict):
            for k, v in raw_ex.items():
                if isinstance(v, dict):
                    en = str(v.get("en", "")).strip()
                    zh = str(v.get("zh", "")).strip()
                    src = str(v.get("src", "")).strip()
                    if en:
                        examples[str(k).strip().lower()] = {
                            "en": en,
                            "zh": zh,
                            "src": src,
                        }

    wb = openpyxl.load_workbook(xlsx_path, data_only=True)
    ws = wb["精简版"]

    units_meta = []
    entries = []
    unique_keys = set()
    global_order = 0

    for u_idx in range(10):
        c_word = u_idx * 2 + 1
        c_mean = u_idx * 2 + 2
        unit_num = u_idx + 1
        u_title = str(ws.cell(1, c_word).value or f"Unit {unit_num}").strip()

        cur_lesson_num = None
        cur_lesson_title = None
        lesson_seq = 0
        lessons_meta = []
        lesson_counts = {}

        for r in range(2, ws.max_row + 1):
            w_val = ws.cell(r, c_word).value
            m_val = ws.cell(r, c_mean).value
            if w_val is None and m_val is None:
                continue

            w_str = str(w_val).strip() if w_val is not None else ""
            m_str = str(m_val).strip() if m_val is not None else ""

            lesson_match = re.match(r"^lesson\s*(\d+)$", w_str, re.IGNORECASE)
            if lesson_match and not m_str:
                cur_lesson_num = int(lesson_match.group(1))
                cur_lesson_title = f"Lesson {cur_lesson_num}"
                lesson_seq = 0
                if cur_lesson_num not in lesson_counts:
                    lesson_counts[cur_lesson_num] = 0
                    lessons_meta.append(
                        {"lesson": cur_lesson_num, "title": cur_lesson_title}
                    )
                continue

            if not w_str or not m_str:
                raise ValueError(
                    f"Unexpected partial row at U{unit_num} row {r}: word={w_str!r}, meaning={m_str!r}"
                )
            if cur_lesson_num is None:
                raise ValueError(f"Word before lesson header at U{unit_num} row {r}")

            lesson_seq += 1
            global_order += 1
            lesson_counts[cur_lesson_num] += 1
            word_key = re.sub(r"\s+", " ", w_str).lower()
            unique_keys.add(word_key)

            entry_obj = {
                "id": f"u{unit_num}_l{cur_lesson_num}_{lesson_seq:03d}",
                "wordKey": word_key,
                "word": w_str,
                "meaning": m_str,
                "unit": unit_num,
                "lesson": cur_lesson_num,
                "order": global_order,
            }
            mnemonic = mnemonics.get(word_key, "")
            if mnemonic:
                entry_obj["mnemonic"] = mnemonic
            ex = examples.get(word_key)
            if ex:
                entry_obj["example"] = ex["en"]
                if ex["zh"]:
                    entry_obj["exampleZh"] = ex["zh"]
                if ex["src"]:
                    entry_obj["exampleSource"] = ex["src"]
            entries.append(entry_obj)

        for lm in lessons_meta:
            lm["count"] = lesson_counts[lm["lesson"]]

        units_meta.append(
            {
                "unit": unit_num,
                "title": u_title,
                "count": sum(lesson_counts.values()),
                "lessons": lessons_meta,
            }
        )

    payload = {
        "version": 1,
        "source": "英语_勘误版-v2.xlsx#精简版",
        "totalEntries": len(entries),
        "uniqueWords": len(unique_keys),
        "units": units_meta,
        "entries": entries,
    }

    out_path.write_text(
        json.dumps(payload, ensure_ascii=False, separators=(",", ":")),
        encoding="utf-8",
    )
    mn_count = sum(1 for e in entries if e.get("mnemonic"))
    ex_count = sum(1 for e in entries if e.get("example"))
    src_count = sum(1 for e in entries if e.get("exampleSource"))
    print(
        f"Extracted {len(entries)} entries ({len(unique_keys)} unique words) "
        f"across {len(units_meta)} units to {out_path} ({out_path.stat().st_size} bytes)\n"
        f"  mnemonics: {mn_count}/{len(entries)} | examples: {ex_count}/{len(entries)} "
        f"| verified exam source: {src_count}/{len(entries)}"
    )


if __name__ == "__main__":
    main()
