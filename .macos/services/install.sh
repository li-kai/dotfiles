#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR

for installer in "$SCRIPT_DIR"/*/install.sh; do
	[[ -x "$installer" ]] || continue
	echo "Running service installer: ${installer#"$SCRIPT_DIR/"}"
	"$installer"
done
