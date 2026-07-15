#!/usr/bin/env bash

# Colors for UI styling
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m' # No Color

# --- STATE ---
FQBN="arduino:avr:uno"   # default; treated as unconfirmed until a board is picked
FQBN_CONFIRMED=0
PORTA=""
SKETCH_DIR=""

# --- PERSISTENCE (ADR-0002: each value at its natural scope) ---
CONFIG_DIR="$HOME/.config"
FQBN_FILE="$CONFIG_DIR/arduino_cli_manager"   # global: board type
SKETCH_STATE_FILE=".arduino_last"             # per-workspace: last sketch (cwd)

# Regex for a well-formed FQBN: vendor:arch:board(:options)
FQBN_RE='^[^:]+:[^:]+:[^:]+'

# --- PREREQUISITE CHECKS (fail fast at startup) ---
ensure_prereqs() {
    local missing=0
    if ! command -v arduino-cli &>/dev/null; then
        echo -e "${RED}Error: 'arduino-cli' not found.${NC}"
        echo -e "Install it with:"
        echo -e "  curl -fsSL https://raw.githubusercontent.com/arduino/arduino-cli/master/install.sh | sh"
        missing=1
    fi
    if ! command -v jq &>/dev/null; then
        echo -e "${RED}Error: 'jq' not found (needed to parse board detection).${NC}"
        echo -e "Install it with:  sudo dnf install jq"
        missing=1
    fi
    [ "$missing" -eq 0 ] || exit 1
}

# --- PERSISTENCE HELPERS ---
save_fqbn() {
    mkdir -p "$CONFIG_DIR"
    printf '%s\n' "$FQBN" > "$FQBN_FILE"
}

save_sketch() {
    [ -n "$SKETCH_DIR" ] && printf '%s\n' "$SKETCH_DIR" > "$SKETCH_STATE_FILE"
}

# Load persisted values, validating each; stale entries are silently ignored.
load_state() {
    if [ -f "$FQBN_FILE" ]; then
        local saved
        saved="$(head -n1 "$FQBN_FILE")"
        if [[ "$saved" =~ $FQBN_RE ]]; then
            FQBN="$saved"
            FQBN_CONFIRMED=1
        fi
    fi
    if [ -f "$SKETCH_STATE_FILE" ]; then
        local saved
        saved="$(head -n1 "$SKETCH_STATE_FILE")"
        if [ -n "$saved" ] && ls "$saved"/*.ino &>/dev/null; then
            SKETCH_DIR="$saved"
        fi
    fi
}

# Warn (don't block) when compiling/uploading with an unconfirmed default FQBN.
warn_if_unconfirmed_fqbn() {
    if [ "$FQBN_CONFIRMED" -eq 0 ]; then
        echo -e "${YELLOW}⚠ Board not confirmed — using default FQBN '${FQBN}'.${NC}"
        echo -e "${YELLOW}  If your board isn't an Uno, pick it via 'Change board/port' first.${NC}"
    fi
}

# Ensure the core implied by the current FQBN (vendor:arch) is installed.
ensure_core() {
    local core
    core="$(echo "$FQBN" | cut -d: -f1,2)"
    if arduino-cli core list 2>/dev/null | grep -q "^${core} "; then
        return 0
    fi
    echo -e "${YELLOW}Core '${core}' is not installed (required for ${FQBN}).${NC}"
    read -p "Install it now? (y/N): " ANS
    if [[ "$ANS" =~ ^[Yy]$ ]]; then
        arduino-cli core update-index
        if arduino-cli core install "$core"; then
            echo -e "${GREEN}✔ Core '${core}' installed.${NC}"
            return 0
        fi
        echo -e "${RED}❌ Core install failed.${NC}"
        return 1
    fi
    echo -e "${RED}Cannot compile without core '${core}'.${NC}"
    return 1
}

# --- HELPER FUNCTIONS ---

# Function to select or create a Sketch
select_sketch() {
    echo -e "\n${YELLOW}Scanning for sketches in the current directory...${NC}"
    SKETCHES=()
    while IFS= read -r dir; do
        dir_clean="${dir#./}"
        if ls "$dir_clean"/*.ino &>/dev/null; then
            SKETCHES+=("$dir_clean")
        fi
    done < <(find . -maxdepth 2 -type d ! -path '*/.*')

    if [ ${#SKETCHES[@]} -eq 0 ]; then
        echo -e "${YELLOW}No existing sketches (.ino) found in this directory.${NC}"
        read -p "Enter a name to create a new sketch: " SKETCH_DIR
        if [ -z "$SKETCH_DIR" ]; then
            echo -e "${RED}Error: Sketch name cannot be empty!${NC}"
            SKETCH_DIR=""
            return 1
        fi
        arduino-cli sketch new "$SKETCH_DIR"
        echo -e "${GREEN}✔ Sketch successfully created at: $SKETCH_DIR${NC}"
    else
        echo -e "Select the sketch you want to use:"
        for i in "${!SKETCHES[@]}"; do
            echo "$((i+1))) ${SKETCHES[$i]}"
        done
        echo "$(( ${#SKETCHES[@]} + 1 ))) [Create a NEW sketch]"

        while true; do
            read -p "Choose sketch (1-$(( ${#SKETCHES[@]} + 1 ))): " CHOSEN_SKETCH
            if [[ "$CHOSEN_SKETCH" =~ ^[0-9]+$ ]]; then
                if [ "$CHOSEN_SKETCH" -ge 1 ] && [ "$CHOSEN_SKETCH" -le "${#SKETCHES[@]}" ]; then
                    SKETCH_DIR="${SKETCHES[$((CHOSEN_SKETCH-1))]}"
                    echo -e "${GREEN}✔ Sketch selected: $SKETCH_DIR${NC}"
                    break
                elif [ "$CHOSEN_SKETCH" -eq "$(( ${#SKETCHES[@]} + 1 ))" ]; then
                    read -p "Enter a name for the new sketch: " SKETCH_DIR
                    if [ -z "$SKETCH_DIR" ]; then
                        echo -e "${RED}Error: Name cannot be empty!${NC}"
                        SKETCH_DIR=""
                        return 1
                    fi
                    arduino-cli sketch new "$SKETCH_DIR"
                    echo -e "${GREEN}✔ Sketch successfully created at: $SKETCH_DIR${NC}"
                    break
                fi
            fi
            echo -e "${RED}Invalid choice! Please select a number from the list.${NC}"
        done
    fi
    save_sketch
}

# Function to select the Board/USB Port (JSON parsing, locale-proof)
select_board() {
    echo -e "\n${YELLOW}Scanning for connected devices...${NC}"

    # Each entry: "address|fqbn|name". Handles both new (detected_ports) and
    # old (top-level array) arduino-cli JSON shapes.
    mapfile -t ENTRIES < <(arduino-cli board list --format json 2>/dev/null | jq -r '
        (if type=="object" then (.detected_ports // []) else . end)
        | (if type=="array" then . else [] end)
        | .[]
        | . as $e
        | ($e.port.address // $e.address // "") as $addr
        | (($e.matching_boards // $e.boards // [])[0]) as $b
        | select($addr != "")
        | "\($addr)|\($b.fqbn // "")|\($b.name // "Unknown")"
    ')

    if [ ${#ENTRIES[@]} -eq 0 ]; then
        echo -e "${RED}No boards auto-detected on USB ports.${NC}"
        read -p "Enter USB port manually (e.g., /dev/ttyACM0) [Leave empty to skip]: " PORTA
        prompt_manual_fqbn
        return
    fi

    echo -e "Select the device you want to use:"
    for i in "${!ENTRIES[@]}"; do
        IFS='|' read -r addr fqbn name <<< "${ENTRIES[$i]}"
        echo "$((i+1))) ${addr}  [${name:-Unknown}]  ${fqbn}"
    done
    echo "$(( ${#ENTRIES[@]} + 1 ))) Enter port manually"

    while true; do
        read -p "Choose an option (1-$(( ${#ENTRIES[@]} + 1 ))): " CHOSEN_BOARD
        if [[ "$CHOSEN_BOARD" =~ ^[0-9]+$ ]]; then
            if [ "$CHOSEN_BOARD" -ge 1 ] && [ "$CHOSEN_BOARD" -le "${#ENTRIES[@]}" ]; then
                IFS='|' read -r addr fqbn name <<< "${ENTRIES[$((CHOSEN_BOARD-1))]}"
                PORTA="$addr"
                if [[ "$fqbn" =~ $FQBN_RE ]]; then
                    FQBN="$fqbn"
                    FQBN_CONFIRMED=1
                    save_fqbn
                    echo -e "${GREEN}✔ Selected: Port $PORTA ($FQBN)${NC}"
                else
                    echo -e "${YELLOW}Board not identified on $PORTA; FQBN unchanged.${NC}"
                    prompt_manual_fqbn
                fi
                break
            elif [ "$CHOSEN_BOARD" -eq "$(( ${#ENTRIES[@]} + 1 ))" ]; then
                read -p "Enter USB port manually (e.g., /dev/ttyACM0): " PORTA
                prompt_manual_fqbn
                break
            fi
        fi
        echo -e "${RED}Invalid choice! Please select a number from the list.${NC}"
    done
}

# Ask for an FQBN when it couldn't be auto-detected. Empty keeps the current one.
prompt_manual_fqbn() {
    read -p "Enter FQBN [leave empty to keep '${FQBN}']: " ENTERED
    if [ -n "$ENTERED" ]; then
        if [[ "$ENTERED" =~ $FQBN_RE ]]; then
            FQBN="$ENTERED"
            FQBN_CONFIRMED=1
            save_fqbn
            echo -e "${GREEN}✔ FQBN set: $FQBN${NC}"
        else
            echo -e "${RED}Invalid FQBN format (expected vendor:arch:board). Keeping '${FQBN}'.${NC}"
        fi
    fi
}

# Compile the current sketch. Returns non-zero on any failure.
do_compile() {
    warn_if_unconfirmed_fqbn
    ensure_core || return 1
    echo -e "\n${BLUE}Compiling sketch: $SKETCH_DIR...${NC}"
    if arduino-cli compile --fqbn "$FQBN" "$SKETCH_DIR"; then
        echo -e "${GREEN}✔ Compiled successfully!${NC}"
        return 0
    fi
    echo -e "${RED}❌ Compilation failed.${NC}"
    return 1
}

# Upload always compiles first (ADR: 'upload' means 'build my code and flash it').
do_upload() {
    do_compile || { echo -e "${RED}Upload cancelled.${NC}"; return 1; }
    echo -e "\n${BLUE}Uploading to board on port $PORTA...${NC}"
    if arduino-cli upload -p "$PORTA" --fqbn "$FQBN" "$SKETCH_DIR"; then
        echo -e "${GREEN}✔ Process complete! Program is running on the Arduino.${NC}"
    else
        echo -e "${RED}❌ Upload failed.${NC}"
    fi
}

# --- MAIN ---
ensure_prereqs
load_state

while true; do
    STATUS_SKETCH=${SKETCH_DIR:-"${RED}None selected${NC}"}
    STATUS_PORTA=${PORTA:-"${RED}None selected${NC}"}
    if [ "$FQBN_CONFIRMED" -eq 1 ]; then
        STATUS_FQBN="${GREEN}${FQBN}${NC}"
    else
        STATUS_FQBN="${YELLOW}${FQBN} (default, unconfirmed)${NC}"
    fi

    echo -e "\n${BLUE}=========================================${NC}"
    echo -e "${BLUE}       ARDUINO CLI MANAGER               ${NC}"
    echo -e "${BLUE}=========================================${NC}"
    echo -e " Active Sketch : ${GREEN}${STATUS_SKETCH}${NC}"
    echo -e " Board/Port    : ${GREEN}${STATUS_PORTA}${NC}"
    echo -e " FQBN          : ${STATUS_FQBN}"
    echo -e "${BLUE}=========================================${NC}"
    echo "1) List connected boards (board list)"
    echo "2) Compile"
    echo "3) Compile & Upload"
    echo "4) Change sketch"
    echo "5) Change board/port"
    echo "6) Exit"
    echo -e "${BLUE}-----------------------------------------${NC}"
    read -p "Choose an option (1-6): " OPTION

    case $OPTION in
        1)
            echo -e "\n${BLUE}Scanning for USB devices...${NC}"
            arduino-cli board list
            ;;
        2)
            if [ -z "$SKETCH_DIR" ]; then
                select_sketch
                [ -z "$SKETCH_DIR" ] && continue
            fi
            do_compile
            ;;
        3)
            if [ -z "$SKETCH_DIR" ]; then
                select_sketch
                [ -z "$SKETCH_DIR" ] && continue
            fi
            if [ -z "$PORTA" ]; then
                select_board
                [ -z "$PORTA" ] && continue
            fi
            do_upload
            ;;
        4)
            select_sketch
            ;;
        5)
            select_board
            ;;
        6)
            echo -e "\n${GREEN}Exiting... Happy coding! 🚀${NC}"
            exit 0
            ;;
        *)
            echo -e "${RED}Invalid choice! Please select a number from 1 to 6.${NC}"
            ;;
    esac
done
