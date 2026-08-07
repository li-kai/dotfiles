# Rclone sync

This LaunchAgent mirrors the `gdrive:Neuro Karaoke Archive V3` catalog into
`~/Music/GoogleDriveAudio` once per day. The upstream publishes on a fixed UTC
schedule. Because launchd uses local calendar time, the agent runs at 05:00;
that corresponds to 21:00 UTC on a Mac configured for Asia/Singapore.

## Install

The macOS installer installs and registers the service automatically. To install
or update it directly:

```sh
./.macos/services/rclone-sync/install.sh
```

The installer requires an `rclone` remote named `gdrive:`. Configure it first
with `rclone config`.

## Diagnostics

```sh
launchctl print "gui/$(id -u)/com.kai.rclone-sync"
tail -f ~/Library/Logs/com.kai.rclone-sync.log
```

## Uninstall

```sh
./.macos/services/rclone-sync/install.sh --uninstall
```
