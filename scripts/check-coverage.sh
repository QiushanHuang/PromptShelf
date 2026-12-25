#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 2 && $# -ne 3 ]]; then
    echo "Usage: $0 <xcresult-or-coverage-report-path> <minimum-percentage> [target-name]"
    exit 2
fi

COVERAGE_INPUT="$1"
MINIMUM="${2:-}"
TARGET_NAME="${3:-}"

if [[ ! -e "$COVERAGE_INPUT" ]]; then
    echo "Coverage input not found: $COVERAGE_INPUT"
    exit 2
fi

if [[ -n "$TARGET_NAME" ]]; then
    COVERAGE="$(
        xcrun xccov view --report --json "$COVERAGE_INPUT" \
            | ruby -rjson -e '
                target = JSON.parse(STDIN.read).fetch("targets").find { |item| item.fetch("name") == ARGV.fetch(0) }
                abort("Could not find target #{ARGV.fetch(0).inspect} in xccov report") unless target
                printf("%.2f\n", target.fetch("lineCoverage") * 100)
            ' "$TARGET_NAME"
    )"
else
    COVERAGE="$(
        xcrun xccov view --report --json "$COVERAGE_INPUT" \
            | ruby -rjson -e 'data = JSON.parse(STDIN.read); printf("%.2f\n", data.fetch("lineCoverage") * 100)'
    )"
fi

if [[ -z "$COVERAGE" ]]; then
    echo "Failed to parse coverage percentage"
    exit 2
fi

if awk -v coverage="$COVERAGE" -v minimum="$MINIMUM" 'BEGIN { exit !(coverage + 0 < minimum + 0) }'; then
    echo "Coverage ${COVERAGE}% is below required ${MINIMUM}%"
    exit 1
fi

echo "Coverage check passed: ${COVERAGE}% >= ${MINIMUM}%"
