"""세무사랑 .DBS 파일 비파괴 구조 분석 (복호화 시도 없음).

- 읽기 전용으로 열기
- SQLite 헤더 고정 필드(offset 16~23) 해석
- 페이지 정렬, 엔트로피, 16바이트 블록 반복(ECB 여부), 0-페이지 존재 여부
- 파일 간 동일 페이지 비교(같은 키·결정적 암호화 여부 추정)
"""
import hashlib
import json
import math
import sys
from collections import Counter


def entropy(b: bytes) -> float:
    if not b:
        return 0.0
    c = Counter(b)
    n = len(b)
    return -sum(v / n * math.log2(v / n) for v in c.values())


def analyze(path: str) -> dict:
    with open(path, "rb") as f:
        data = f.read()
    hdr = data[:100]
    page_size = int.from_bytes(hdr[16:18], "big")
    if page_size == 1:
        page_size = 65536
    info = {
        "file": path.rsplit("/", 1)[-1],
        "size": len(data),
        "sha256": hashlib.sha256(data).hexdigest(),
        "magic_0_16_hex": hdr[:16].hex(" "),
        "is_plain_sqlite": hdr[:16] == b"SQLite format 3\x00",
        "hdr16_23_hex": hdr[16:24].hex(" "),
        "page_size": page_size,
        "write_version": hdr[18],
        "read_version": hdr[19],
        "reserved_bytes": hdr[20],
        "max_payload_frac": hdr[21],
        "min_payload_frac": hdr[22],
        "leaf_payload_frac": hdr[23],
        "pages_aligned": len(data) % page_size == 0 if page_size else None,
        "page_count": len(data) // page_size if page_size else None,
        "hdr_page_count_field_raw": int.from_bytes(hdr[28:32], "big"),
        "entropy_whole": round(entropy(data), 4),
    }
    pages = [data[i:i + page_size] for i in range(0, len(data), page_size)]
    ents = [entropy(p) for p in pages]
    info["entropy_page_min"] = round(min(ents), 4)
    info["entropy_page_max"] = round(max(ents), 4)
    info["zero_pages"] = sum(1 for p in pages if p.count(0) == len(p))
    low = [i + 1 for i, e in enumerate(ents) if e < 7.0]
    info["low_entropy_pages(<7.0)"] = low[:20]
    # ECB 검출: 페이지 내부 16바이트 블록 중복
    dup_blocks = 0
    for p in pages:
        blocks = [p[i:i + 16] for i in range(0, len(p), 16)]
        dup_blocks += len(blocks) - len(set(blocks))
    info["dup_16B_blocks_within_pages"] = dup_blocks
    # 평문 ASCII 문자열 흔적(8자 이상 연속 출력가능 문자)
    import re
    ascii_hits = re.findall(rb"[\x20-\x7e]{8,}", data)
    info["ascii_runs_ge8"] = len(ascii_hits)
    info["ascii_samples"] = [h[:40].decode("ascii") for h in ascii_hits[:5]]
    info["_pages"] = pages
    return info


def main(paths):
    results = [analyze(p) for p in paths]
    # 파일 간 같은 페이지 번호 비교
    cross = {}
    for i in range(len(results)):
        for j in range(i + 1, len(results)):
            a, b = results[i]["_pages"], results[j]["_pages"]
            same_pos = [k + 1 for k in range(min(len(a), len(b))) if a[k] == b[k]]
            set_b = set(b)
            same_any = sum(1 for p in a if p in set_b)
            # 페이지 앞 16바이트(첫 암호블록) 동일 여부
            first16 = sum(1 for k in range(min(len(a), len(b))) if a[k][:16] == b[k][:16])
            key = f'{results[i]["file"]} vs {results[j]["file"]}'
            cross[key] = {
                "identical_pages_same_pos": len(same_pos),
                "identical_pages_same_pos_list": same_pos[:20],
                "identical_pages_any_pos": same_any,
                "same_first16B_same_pos": first16,
            }
    for r in results:
        r.pop("_pages")
    print(json.dumps({"files": results, "cross": cross}, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main(sys.argv[1:])
