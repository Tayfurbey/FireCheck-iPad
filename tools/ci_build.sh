#!/bin/bash
# Verilen dalı GitHub'da derler ve hataları yazar.
cd "$(dirname "$0")/.."
B=${1:-main}; [ "$2" = go ] && gh workflow run Derle --ref "$B" >/dev/null; sleep 8
ID=$(gh run list -w Derle -b "$B" -L 1 --json databaseId -q '.[0].databaseId')
until [ "$(gh run view "$ID" --json status -q .status 2>/dev/null)" = completed ]; do sleep 6; done
gh run view "$ID" --json conclusion,databaseId -q '.conclusion+" "+(.databaseId|tostring)'
gh run view "$ID" --log 2>/dev/null | grep -oE "(FireCheck/[A-Za-z]+\.swift:[0-9]+:[0-9]+: (error|warning): .*|error: .*)" | sort -u | cut -c1-260 | head -60
