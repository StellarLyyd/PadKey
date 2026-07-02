# PadKey Daemon Runtime

`padkeyd` is the headless local computer-use runtime. `PadKey.app` still owns the existing UI, but the production direction is for the app to become a client of this daemon.

## Build

`./script/build_and_run.sh --agent` builds and packages:

- `PadKey.app/Contents/MacOS/padkey`
- `PadKey.app/Contents/Resources/Tools/padkeyd`
- `PadKey.app/Contents/Resources/Tools/padkeyctl`

## Install

Install the user LaunchAgent:

```sh
./script/install_padkeyd_launch_agent.sh
```

Uninstall it:

```sh
./script/install_padkeyd_launch_agent.sh --uninstall
```

## CLI

```sh
~/Applications/PadKey.app/Contents/Resources/Tools/padkeyctl status
~/Applications/PadKey.app/Contents/Resources/Tools/padkeyctl diagnose
~/Applications/PadKey.app/Contents/Resources/Tools/padkeyctl observe
~/Applications/PadKey.app/Contents/Resources/Tools/padkeyctl eval
~/Applications/PadKey.app/Contents/Resources/Tools/padkeyctl request-accessibility
~/Applications/PadKey.app/Contents/Resources/Tools/padkeyctl plan "open Safari"
~/Applications/PadKey.app/Contents/Resources/Tools/padkeyctl run "open Safari"
~/Applications/PadKey.app/Contents/Resources/Tools/padkeyctl run "hello"
```

## Current Runtime Boundary

The daemon now owns the status surface, observation snapshot, deterministic planning gateway, support-tier matrix, safety policy, eval manifest, JSONL event log, safe action executor, and verification response contract.

`padkeyctl run` performs one full local turn:

```text
instruction -> observe -> plan -> safety gate -> execute -> verify -> observe
```

The first executor covers app open/switch, wait/re-observe, screen-permission checks, keyboard shortcuts, typing, scrolling, and visible AX controls. AX controls, typing, shortcuts, and scrolling require Accessibility permission for `padkeyd`. Use `padkeyctl request-accessibility` to trigger the macOS permission panel.

If `padkeyctl status` reports Accessibility is missing, grant Accessibility to `padkeyd` or the packaged `PadKey.app` tools in System Settings. macOS treats the daemon binary as its own process, so this can differ from the foreground app permission.
