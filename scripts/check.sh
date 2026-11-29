#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
runtime="$HOME/Library/Application Support/Classroom Captions"
python="$runtime/venv/bin/python"
"$python" -m unittest discover -s tests
scripts/build-app.sh

testdir="$(mktemp -d "${TMPDIR:-/tmp}/classroom-captions.XXXXXX")"
trap 'rm -rf "$testdir"' EXIT
xcrun swiftc Sources/Audio.swift tests/SpeechSegmentsTests.swift -o "$testdir/test-segments"
"$testdir/test-segments"
xcrun swiftc Sources/Localization.swift Sources/Preferences.swift Sources/Overlay.swift tests/OverlayTests.swift -o "$testdir/test-overlay"
"$testdir/test-overlay"
say -v Yuna -o "$testdir/lesson.aiff" '안녕하세요. 오늘은 인디자인에서 본문 단락 스타일을 만들고, 글줄 간격을 조정하겠습니다.'
say -v Yuna -o "$testdir/tools.aiff" '지금 화면 왼쪽 도구 막대에서 문자 도구를 선택해 주세요.'
say -v Yuna -o "$testdir/export.aiff" '내보내기 버튼을 누르고 피디에프로 저장해 주세요.'
say -v Yuna -r 175 -o "$testdir/long.aiff" '우리가 작업할 문서 크기는 이백십 밀리미터 곱하기 이백구십칠 밀리미터입니다. 중간에 질문이 있으면 말씀해 주세요.'
ffmpeg -v error -i "$testdir/lesson.aiff" -i "$testdir/tools.aiff" -i "$testdir/export.aiff" -i "$testdir/long.aiff" \
    -f lavfi -t 0.8 -i anullsrc=r=22050:cl=mono \
    -filter_complex '[0:a][4:a][1:a][4:a][2:a][4:a][3:a]concat=n=7:v=0:a=1[a]' -map '[a]' "$testdir/lesson.wav"

verification=(--verify-audio "$testdir/lesson.wav" --verify-live)
if [[ "${1:-}" == '--hy-mt2' ]]; then verification+=(--verify-hy-mt2); fi
sandbox-exec -p '(version 1) (allow default) (deny network-outbound)' \
    '.build/수업 자막.app/Contents/MacOS/ClassroomCaptions' "${verification[@]}" \
    | tee "$testdir/captions.jsonl"

"$python" - "$testdir/captions.jsonl" "${1:-}" <<'PY'
import json
import re
import sys
from pathlib import Path

rows = [json.loads(raw) for raw in Path(sys.argv[1]).read_text().splitlines() if raw.startswith("{")]
assert all(row["provider"] == "offline" for row in rows), rows
finals = [row for row in rows if row["final"]]
assert len(finals) >= 4, rows
expected_engine = "hy-mt2" if sys.argv[2] == "--hy-mt2" else "m2m100"
assert all(row["translation_model"] == expected_engine for row in finals), finals
assert all(row["translation_model"] == "m2m100" for row in rows if not row["final"]), rows
first_final = finals[0]
early = [row for row in rows if not row["final"] and row["phrase"] == first_final["phrase"]
         and row["elapsed_ms"] < first_final["elapsed_ms"]]
assert len(early) >= 2, rows
assert early[0]["elapsed_ms"] < 3000 and first_final["elapsed_ms"] - early[0]["elapsed_ms"] >= 1000, rows
captions = "\n".join(row["translation"] for row in finals)
for term in ("InDesign", "段落", "行間", "ツール", "エクスポート", "PDF"):
    assert term in captions, (term, captions)
assert re.search(r"210\s*mm\s*×\s*297\s*mm", captions), captions
assert "質問" in captions and not any(word in captions for word in ("ドア", "倍数", "中途半端")), captions
assert all(0 < row["asr_ms"] + row["mt_ms"] < 4_000 for row in rows), rows
print(f"Offline app test passed with {len(finals)} final captions and first live draft at {early[0]['elapsed_ms']} ms.")
PY

say -v Kyoko -o "$testdir/japanese-first.aiff" 'ファイルを開いて、PDFとして書き出してください。'
say -v Kyoko -o "$testdir/japanese-second.aiff" '質問があれば教えてください。'
say -v Kyoko -r 185 -o "$testdir/japanese-short.aiff" 'はい。'
ffmpeg -v error -i "$testdir/japanese-first.aiff" -i "$testdir/japanese-second.aiff" -i "$testdir/japanese-short.aiff" \
    -f lavfi -t 0.8 -i anullsrc=r=22050:cl=mono \
    -filter_complex '[0:a][3:a][1:a][3:a]concat=n=4:v=0:a=1,volume=-27dB[quiet];[quiet][2:a][3:a]concat=n=3:v=0:a=1,pan=stereo|FL=c0|FR=c0[a]' \
    -map '[a]' -ar 48000 "$testdir/japanese.wav"
verification=(--verify-audio "$testdir/japanese.wav" --verify-direction ja-ko --verify-live --verify-open-settings)
if [[ "${1:-}" == '--hy-mt2' ]]; then verification+=(--verify-hy-mt2); fi
sandbox-exec -p '(version 1) (allow default) (deny network-outbound)' \
    '.build/수업 자막.app/Contents/MacOS/ClassroomCaptions' "${verification[@]}" > "$testdir/japanese.jsonl"

"$python" - "$testdir/japanese.jsonl" <<'PY'
import json
import re
import sys
from pathlib import Path

rows = [json.loads(line) for line in Path(sys.argv[1]).read_text().splitlines() if line.startswith("{")]
finals = [row for row in rows if row["final"]]
assert len(finals) >= 3, rows
assert "PDF" in finals[0]["translation"] and "질문" in finals[-2]["translation"], finals
assert "はい" in finals[-1]["source"] and re.search(r"[가-힣]", finals[-1]["translation"]), finals
assert all(1 <= len(row["displayed_captions"]) <= 2 and row["displayed_captions"][-1] == row["translation"]
           for row in rows), rows
assert finals[-1]["displayed_captions"] == [row["translation"] for row in finals[-2:]], finals
assert any(not row["final"] for row in rows), rows
print("Quiet Japanese audio and a short reply produced Korean captions and respected the two-caption limit.")
PY

ffmpeg -v error -f lavfi -i 'anoisesrc=color=pink:amplitude=0.010:duration=7.5:sample_rate=48000:seed=316' \
    "$testdir/background.wav"
noise_status=0
sandbox-exec -p '(version 1) (allow default) (deny network-outbound)' \
    '.build/수업 자막.app/Contents/MacOS/ClassroomCaptions' --verify-audio "$testdir/background.wav" --verify-direction ja-ko --verify-live \
    > "$testdir/background.jsonl" 2> "$testdir/background.error" || noise_status=$?
if [[ "$noise_status" != 1 || -s "$testdir/background.jsonl" || -s "$testdir/background.error" ]]; then
    cat "$testdir/background.jsonl" "$testdir/background.error" >&2
    exit 1
fi
printf 'Steady background noise produced no captions.\n'
