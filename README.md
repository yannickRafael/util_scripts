# util_scripts

A personal toolbox of standalone Bash utilities — quality-of-life wrappers around
common command-line chores on Linux (tested on Fedora). Each tool lives in its own
directory, is independent of the others, and ships with its own README.

## Tools

| Tool | What it does |
|------|--------------|
| [`arduino_cli/`](./arduino_cli/) | Interactive menu front-end for `arduino-cli` — scan, compile, and upload Arduino sketches from the current directory without memorising CLI flags. |
| [`monitor_and_upload/`](./monitor_and_upload/) | Daemon that watches a directory with `inotifywait` and auto-uploads new files to a remote server over SSH (`rsync`/`scp`), with start/stop/status control. |

## Usage

Each tool is self-contained. See the README inside its directory for prerequisites,
configuration, and examples:

- [arduino_cli/README.md](./arduino_cli/README.md)
- [monitor_and_upload/monitor_and_upload.md](./monitor_and_upload/monitor_and_upload.md)

## Requirements

- A Linux system with Bash 4+
- Per-tool dependencies (e.g. `arduino-cli` and `jq`; `inotify-tools`, `sshpass`,
  `rsync`) — listed in each tool's README.

## License

See [LICENSE](./LICENSE).
