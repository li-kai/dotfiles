# Audio input priority

This is a dependency-free macOS agent that keeps the Elgato Wave:3 selected as
the default input whenever it is connected. It uses CoreAudio property
listeners, so it reacts to device and default-input changes without polling.

## Install

The macOS installer installs the agent automatically. To install or update it
directly:

```sh
./.macos/services/audio-input-priority/install.sh
```

The enforced CoreAudio input name is `Elgato Wave:3`. No hardware-specific UID
or machine-local configuration is stored in the source or LaunchAgent.

## Diagnostics

```sh
launchctl print "gui/$(id -u)/com.kai.audio-input-priority"
~/.local/libexec/audio-input-priority --list
tail -f ~/Library/Logs/com.kai.audio-input-priority.error.log
```

## Uninstall

```sh
./.macos/services/audio-input-priority/install.sh --uninstall
```
