# macOS services

Each child directory contains a self-contained per-user service and an
idempotent `install.sh`. The macOS installer runs `services/install.sh`, which
executes each executable child `install.sh`.
