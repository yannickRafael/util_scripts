# Arduino CLI - Interactive Manager

An interactive Bash utility designed to streamline Arduino development on Fedora Linux using the **Arduino CLI**. Instead of dealing with verbose terminal commands or fighting complex IDE configurations, this script provides a clean, prompt-based dashboard to manage, compile, and upload your projects on the fly.

---

## 🚀 Features

* **Zero-Setup Launch:** Jumps directly into the main action menu without forcing you through configuration questions first.
* **Auto-Discovery:** Scans and presents any connected USB Arduino devices in a numbered selection list.
* **Smart Sketch Scanning:** Searches your current working directory (up to 2 levels deep) for existing `.ino` projects and lets you load them instantly.
* **Interactive Project Creation:** Start a brand new sketch right from the menu if no files exist yet.
* **Contextual Prompts:** Compiles and uploads intelligently. It only asks you to select a sketch or a USB port when you trigger an action that actually needs them.

---

## 🛠️ Prerequisites

Before running the script, make sure the `arduino-cli` is installed and configured on your system:

1. **Install Arduino CLI:**
   ```bash
   curl -fsSL [https://raw.githubusercontent.com/arduino/arduino-cli/master/install.sh](https://raw.githubusercontent.com/arduino/arduino-cli/master/install.sh) | sh
