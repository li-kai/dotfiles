#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR

"$SCRIPT_DIR/settings.sh"
"$SCRIPT_DIR/services/install.sh"
