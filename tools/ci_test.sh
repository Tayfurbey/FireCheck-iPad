#!/bin/bash
# Kullanım: ci_test.sh ["unit|testInk testText"]  (boşsa hepsi; "|" ayrı makine, boşluk aynı makinede sırayla)
# Testleri GitHub'da başlatır, biten sonucu ve ekran görüntülerini shots/ klasörüne indirir.
cd "$(dirname "$0")/.."
OLD=$(gh run list -w Test -L 1 --json databaseId -q '.[0].databaseId')
gh workflow run Test --ref "$(git branch --show-current)" ${1:+-f tests="$1"}
for i in $(seq 20); do sleep 2; ID=$(gh run list -w Test -L 1 --json databaseId -q '.[0].databaseId'); [ -n "$ID" ] && [ "$ID" != "$OLD" ] && break; done
# Bağlantı koparsa yeniden izle
until [ "$(gh run view "$ID" --json status -q .status 2>/dev/null)" = completed ]; do gh run watch "$ID" --interval 10 >/dev/null 2>&1 || sleep 5; done
gh run view "$ID" --json conclusion,jobs -q '.conclusion, (.jobs[]|.name+" "+.conclusion+" "+.startedAt+" "+.completedAt)'
mkdir -p "shots/$ID" && gh run download "$ID" -D "shots/$ID"
grep -rhE "error:|Test Case.*(passed|failed)|Fatal|Terminating|^HIZ" "shots/$ID" --include=test.log | sort -u | cut -c1-300 | head -70
for p in ink text audio files tools study daily folder tabs galeri fold corner; do ../iPad-Tablet/.venv/Scripts/python.exe tools/sheet.py "shots/$ID" $p shots/$p.png & done; wait
