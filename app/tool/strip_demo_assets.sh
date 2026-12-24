#!/usr/bin/env bash
# Run before a store/production build so no fictional data or portraits ship in the binary.
set -euo pipefail
cd "$(dirname "$0")/.."
rm -rf assets/demo
PY=$(command -v python || command -v python3)
"$PY" - <<'PY'
import re
s = open('pubspec.yaml', encoding='utf-8').read()
s = re.sub(r"\n  assets:\n(?:    .*\n)+", "\n", s)
open('pubspec.yaml', 'w', encoding='utf-8').write(s)
PY
echo "demo assets removed; DemoRepository will return an empty list"
