# Classroom Captions

When a user shares this repository URL and asks to install the app, clone it on their local machine, read this file, and run `./scripts/install.sh` from the clone. Use `./scripts/install.sh --hy-mt2` if the user requests Hy-MT2.

- Installation requires Apple Silicon, macOS 15 or newer, and the macOS 15 or newer SDK from Xcode or its Command Line Tools. If the tools are missing, use `xcode-select --install` and resume once Apple's installer finishes.
- The script prepares Python and downloads checksummed public model files. It builds and installs `~/Applications/수업 자막.app`. No administrator access or API key is needed for the default engine.
- On a successful install, report the app path. To open it when requested, use `open "$HOME/Applications/수업 자막.app"`. The user chooses an interface language on first launch and starts audio capture from the menu bar or overlay context menu.
- See [README.md](README.md) for setup and model details. Run `./scripts/check.sh` for developer verification on a Mac with the tools and voices listed there.
