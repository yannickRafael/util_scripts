#!/bin/bash

# File Monitor and Upload Daemon Script
# This script runs as a background daemon to monitor and upload files to a remote server

# Default Configuration
DEFAULT_SOURCE_FOLDER="/path/to/monitor"
DEFAULT_LOG_FILE="./file_monitor.log"
DEFAULT_PID_FILE="./file_monitor.pid"
DEFAULT_REMOTE_USER="user"
DEFAULT_REMOTE_HOST="remote.server.ip"
DEFAULT_REMOTE_PATH="/remote/server/folder/to/upload"
DEFAULT_REMOTE_PORT="22"

# Initialize with defaults
SOURCE_FOLDER="$DEFAULT_SOURCE_FOLDER"
LOG_FILE="$DEFAULT_LOG_FILE"
PID_FILE="$DEFAULT_PID_FILE"
REMOTE_USER="$DEFAULT_REMOTE_USER"
REMOTE_HOST="$DEFAULT_REMOTE_HOST"
REMOTE_PATH="$DEFAULT_REMOTE_PATH"
REMOTE_PORT="$DEFAULT_REMOTE_PORT"

# Password file location
PASSWORD_FILE="/root/.file_monitor_pass"

# Upload method: "scp" or "rsync"
UPLOAD_METHOD="rsync"

# Accepted file extensions (space-separated, case-insensitive)
# Leave empty to accept ALL file types: ACCEPTED_EXTENSIONS=""
ACCEPTED_EXTENSIONS="pdf"

# Filename patterns to EXCLUDE (space-separated, case-sensitive)
# Files matching these patterns will be skipped
EXCLUDED_PATTERNS="tmp.* .* *~ *.tmp *.temp *.bak *.swp *.log"

# Maximum wait time for file to be closed (in seconds)
MAX_WAIT_TIME=30

# Check interval when waiting for file to be closed (in seconds)
CHECK_INTERVAL=2

# Function to show usage
show_usage() {
    cat << EOF
Usage: $0 {start|stop|restart|status|test} [OPTIONS]

Commands:
  start   - Start the file monitor daemon
  stop    - Stop the file monitor daemon
  restart - Restart the file monitor daemon
  status  - Show daemon status
  test    - Test connection to remote server

Options:
  -s, --source <path>        Source folder to monitor (default: $DEFAULT_SOURCE_FOLDER)
  -l, --log <path>           Log file path (default: $DEFAULT_LOG_FILE)
  -p, --pid <path>           PID file path (default: $DEFAULT_PID_FILE)
  -u, --user <username>      Remote username (default: $DEFAULT_REMOTE_USER)
  -h, --host <hostname>      Remote host (default: $DEFAULT_REMOTE_HOST)
  -r, --remote-path <path>   Remote destination path (default: $DEFAULT_REMOTE_PATH)
  -P, --port <port>          Remote SSH port (default: $DEFAULT_REMOTE_PORT)
  --help                     Show this help message

Examples:
  $0 start
  $0 start -s /home/user/uploads -h 192.168.1.100 -u admin
  $0 stop -p /var/run/monitor.pid
  $0 status

Note: Password will be read from $PASSWORD_FILE
      Create this file with: echo "your_password" > $PASSWORD_FILE && chmod 600 $PASSWORD_FILE
EOF
    exit 1
}

# Parse command line arguments
COMMAND=""
parse_arguments() {
    # First argument should be the command
    if [ $# -eq 0 ]; then
        show_usage
    fi
    
    COMMAND="$1"
    shift
    
    # Validate command
    case "$COMMAND" in
        start|stop|restart|status|test)
            ;;
        --help)
            show_usage
            ;;
        *)
            echo "ERROR: Invalid command '$COMMAND'"
            show_usage
            ;;
    esac
    
    # Parse optional flags
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -s|--source)
                SOURCE_FOLDER="$2"
                shift 2
                ;;
            -l|--log)
                LOG_FILE="$2"
                shift 2
                ;;
            -p|--pid)
                PID_FILE="$2"
                shift 2
                ;;
            -u|--user)
                REMOTE_USER="$2"
                shift 2
                ;;
            -h|--host)
                REMOTE_HOST="$2"
                shift 2
                ;;
            -r|--remote-path)
                REMOTE_PATH="$2"
                shift 2
                ;;
            -P|--port)
                REMOTE_PORT="$2"
                shift 2
                ;;
            --help)
                show_usage
                ;;
            *)
                echo "ERROR: Unknown option '$1'"
                show_usage
                ;;
        esac
    done
}

# Check if script is run with root privileges
if [ "$EUID" -ne 0 ]; then
    echo "This script must be run as root (use sudo)"
    exit 1
fi

# Check if inotify-tools is installed
if ! command -v inotifywait &> /dev/null; then
    echo "ERROR: inotifywait is not installed"
    echo "Please install it with: sudo apt-get install inotify-tools"
    exit 1
fi

# Check if lsof is installed
if ! command -v lsof &> /dev/null; then
    echo "ERROR: lsof is not installed"
    echo "Please install it with: sudo apt-get install lsof"
    exit 1
fi

# Check if sshpass is installed
if ! command -v sshpass &> /dev/null; then
    echo "ERROR: sshpass is not installed (required for password authentication)"
    echo "Please install it with: sudo apt-get install sshpass"
    exit 1
fi

# Function to prompt for password and save it
setup_password() {
    echo ""
    echo "Password file not found at: $PASSWORD_FILE"
    echo "Please enter the remote server password:"
    read -s REMOTE_PASSWORD
    echo ""
    echo "Confirm password:"
    read -s REMOTE_PASSWORD_CONFIRM
    echo ""
    
    if [ "$REMOTE_PASSWORD" != "$REMOTE_PASSWORD_CONFIRM" ]; then
        echo "ERROR: Passwords do not match"
        exit 1
    fi
    
    if [ -z "$REMOTE_PASSWORD" ]; then
        echo "ERROR: Password cannot be empty"
        exit 1
    fi
    
    # Save password to file with secure permissions
    echo "$REMOTE_PASSWORD" > "$PASSWORD_FILE"
    chmod 600 "$PASSWORD_FILE"
    echo "Password saved to $PASSWORD_FILE (secure permissions set)"
    echo ""
}

# Function to load password from file
load_password() {
    if [ ! -f "$PASSWORD_FILE" ]; then
        if [ "$COMMAND" = "start" ] || [ "$COMMAND" = "test" ] || [ "$COMMAND" = "restart" ]; then
            setup_password
        else
            echo "ERROR: Password file not found at $PASSWORD_FILE"
            echo "Run '$0 start' or '$0 test' to set up the password"
            exit 1
        fi
    fi
    
    # Check file permissions
    local perms=$(stat -c "%a" "$PASSWORD_FILE" 2>/dev/null || stat -f "%Lp" "$PASSWORD_FILE" 2>/dev/null)
    if [ "$perms" != "600" ]; then
        echo "WARNING: Password file has insecure permissions ($perms)"
        echo "Fixing permissions..."
        chmod 600 "$PASSWORD_FILE"
    fi
    
    REMOTE_PASSWORD=$(cat "$PASSWORD_FILE")
    
    if [ -z "$REMOTE_PASSWORD" ]; then
        echo "ERROR: Password file is empty"
        rm -f "$PASSWORD_FILE"
        if [ "$COMMAND" = "start" ] || [ "$COMMAND" = "test" ] || [ "$COMMAND" = "restart" ]; then
            setup_password
        else
            exit 1
        fi
    fi
}

# Function to build SSH command options
build_ssh_options() {
    echo "-p $REMOTE_PORT -o StrictHostKeyChecking=no"
}

# Function to build SSH command with password
build_ssh_command() {
    local ssh_opts=$(build_ssh_options)
    echo "sshpass -p '$REMOTE_PASSWORD' ssh $ssh_opts"
}

# Function to test remote server connection
test_connection() {
    local ssh_cmd=$(build_ssh_command)
    
    echo "Testing connection to $REMOTE_USER@$REMOTE_HOST:$REMOTE_PORT..."
    
    if eval "$ssh_cmd -o ConnectTimeout=10 -o BatchMode=no '$REMOTE_USER@$REMOTE_HOST' 'echo Connection successful'" 2>/dev/null | grep -q "Connection successful"; then
        echo "✓ Connection successful!"
        echo "Testing remote path access..."
        if eval "$ssh_cmd '$REMOTE_USER@$REMOTE_HOST' 'test -d $REMOTE_PATH && echo Path accessible'" 2>/dev/null | grep -q "Path accessible"; then
            echo "✓ Remote path '$REMOTE_PATH' is accessible"
            return 0
        else
            echo "✗ Remote path '$REMOTE_PATH' is not accessible or does not exist"
            return 1
        fi
    else
        echo "✗ Connection failed!"
        echo "Please check:"
        echo "  - Remote host is reachable"
        echo "  - Username and password are correct"
        echo "  - SSH service is running on port $REMOTE_PORT"
        return 1
    fi
}

# Function to upload file to remote server
upload_file() {
    local source_file="$1"
    local filename=$(basename "$source_file")
    local ssh_opts=$(build_ssh_options)
    
    if [ "$UPLOAD_METHOD" = "rsync" ]; then
        # Use rsync for reliable transfer with progress
        local rsync_cmd="sshpass -p '$REMOTE_PASSWORD' rsync -avz --partial --progress -e 'ssh $ssh_opts' '$source_file' '$REMOTE_USER@$REMOTE_HOST:$REMOTE_PATH/'"
        
        if eval "$rsync_cmd" >> "$LOG_FILE" 2>&1; then
            return 0
        else
            return 1
        fi
    else
        # Use scp
        if sshpass -p "$REMOTE_PASSWORD" scp $ssh_opts "$source_file" "$REMOTE_USER@$REMOTE_HOST:$REMOTE_PATH/" >> "$LOG_FILE" 2>&1; then
            return 0
        else
            return 1
        fi
    fi
}

# Function to log messages with timestamp
log_message() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') - $1" >> "$LOG_FILE"
}

# Function to check if filename matches excluded patterns
is_filename_excluded() {
    local filename="$1"
    
    # If no exclusion patterns specified, don't exclude anything
    if [ -z "$EXCLUDED_PATTERNS" ]; then
        return 1
    fi
    
    # Check if filename matches any excluded pattern
    for pattern in $EXCLUDED_PATTERNS; do
        # Use shell pattern matching
        case "$filename" in
            $pattern)
                return 0  # File is excluded
                ;;
        esac
    done
    
    return 1  # File is not excluded
}

# Function to check if file extension is accepted
is_extension_allowed() {
    local filename="$1"
    
    # If no extensions specified, accept all files
    if [ -z "$ACCEPTED_EXTENSIONS" ]; then
        return 0
    fi
    
    # Get file extension (convert to lowercase for case-insensitive comparison)
    local extension="${filename##*.}"
    extension=$(echo "$extension" | tr '[:upper:]' '[:lower:]')
    
    # If file has no extension, reject it
    if [ "$extension" = "$filename" ]; then
        return 1
    fi
    
    # Check if extension is in the accepted list
    for allowed_ext in $ACCEPTED_EXTENSIONS; do
        allowed_ext=$(echo "$allowed_ext" | tr '[:upper:]' '[:lower:]')
        if [ "$extension" = "$allowed_ext" ]; then
            return 0
        fi
    done
    
    return 1
}

# Function to check if file is open by any process
is_file_open() {
    local filepath="$1"
    
    # Use lsof to check if file is open
    # Redirect stderr to /dev/null to suppress error messages
    if lsof "$filepath" > /dev/null 2>&1; then
        return 0  # File is open
    else
        return 1  # File is not open
    fi
}

# Function to wait for file to be closed
wait_for_file_closed() {
    local filepath="$1"
    local filename=$(basename "$filepath")
    local elapsed=0
    
    # Check if file is open
    while is_file_open "$filepath"; do
        if [ $elapsed -ge $MAX_WAIT_TIME ]; then
            log_message "TIMEOUT: '$filename' still open after ${MAX_WAIT_TIME}s, skipping"
            return 1  # Timeout
        fi
        
        log_message "WAITING: '$filename' is still open, waiting ${CHECK_INTERVAL}s..."
        sleep $CHECK_INTERVAL
        elapsed=$((elapsed + CHECK_INTERVAL))
    done
    
    # Add a small delay after file is closed to ensure write operations are complete
    sleep 1
    
    return 0  # File is closed
}

# Function to check if daemon is running
is_running() {
    if [ -f "$PID_FILE" ]; then
        PID=$(cat "$PID_FILE")
        if ps -p "$PID" > /dev/null 2>&1; then
            return 0
        else
            rm -f "$PID_FILE"
            return 1
        fi
    fi
    return 1
}

# Function to process a file
process_file() {
    local file="$1"
    local SOURCE_PATH="$SOURCE_FOLDER/$file"
    
    # Check if file still exists (it might have been deleted)
    if [ ! -f "$SOURCE_PATH" ]; then
        log_message "SKIPPED: '$file' - file no longer exists"
        return
    fi
    
    # Check if filename matches excluded patterns
    if is_filename_excluded "$file"; then
        log_message "SKIPPED: '$file' - matches excluded pattern"
        return
    fi
    
    # Check if file extension is allowed
    if ! is_extension_allowed "$file"; then
        log_message "SKIPPED: '$file' - extension not allowed"
        return
    fi
    
    # Wait for file to be closed
    if ! wait_for_file_closed "$SOURCE_PATH"; then
        return  # Timeout or error
    fi
    
    # Upload the file
    log_message "UPLOADING: '$file' to $REMOTE_USER@$REMOTE_HOST:$REMOTE_PATH/"
    if upload_file "$SOURCE_PATH"; then
        log_message "SUCCESS: Uploaded '$file' to remote server"
        # Optionally remove the file after successful upload
        # Uncomment the next line if you want to delete files after upload
        # rm -f "$SOURCE_PATH"
    else
        log_message "ERROR: Failed to upload '$file'"
    fi
}

# Function to start the daemon
start_daemon() {
    if is_running; then
        echo "File monitor daemon is already running (PID: $(cat $PID_FILE))"
        exit 1
    fi
    
    # Validate that source folder exists
    if [ ! -d "$SOURCE_FOLDER" ]; then
        echo "ERROR: Source folder '$SOURCE_FOLDER' does not exist"
        exit 1
    fi
    
    # Load password
    load_password
    
    # Test connection to remote server
    echo "Testing connection to remote server..."
    if ! test_connection; then
        echo "ERROR: Cannot connect to remote server. Please check configuration."
        exit 1
    fi
    
    echo "Starting file monitor daemon..."
    log_message "Starting file monitor daemon - Source: $SOURCE_FOLDER"
    log_message "Remote destination: $REMOTE_USER@$REMOTE_HOST:$REMOTE_PATH/"
    log_message "Upload method: $UPLOAD_METHOD"
    if [ -n "$ACCEPTED_EXTENSIONS" ]; then
        log_message "Accepted file extensions: $ACCEPTED_EXTENSIONS"
    else
        log_message "Accepting all file types (no extension filter)"
    fi
    if [ -n "$EXCLUDED_PATTERNS" ]; then
        log_message "Excluded filename patterns: $EXCLUDED_PATTERNS"
    fi
    log_message "File close check: enabled (max wait: ${MAX_WAIT_TIME}s)"
    
    # Start daemon process in background
    (
        # Use inotifywait to monitor for new files
        # Events: close_write (file closed after being written), moved_to (file moved into directory)
        inotifywait -m -e close_write -e moved_to --format '%f' "$SOURCE_FOLDER" 2>/dev/null | \
        while read -r file; do
            if [ -n "$file" ]; then
                process_file "$file"
            fi
        done
    ) &
    
    # Store PID
    echo $! > "$PID_FILE"
    echo "File monitor daemon started with PID: $!"
    log_message "Daemon started with PID: $!"
}

# Function to stop the daemon
stop_daemon() {
    if ! is_running; then
        echo "File monitor daemon is not running"
        exit 1
    fi
    
    PID=$(cat "$PID_FILE")
    echo "Stopping file monitor daemon (PID: $PID)..."
    
    # Kill the main process and all its children (inotifywait)
    pkill -P "$PID" 2>/dev/null
    kill "$PID" 2>/dev/null
    
    # Wait for process to stop
    for i in {1..10}; do
        if ! ps -p "$PID" > /dev/null 2>&1; then
            rm -f "$PID_FILE"
            echo "File monitor daemon stopped"
            log_message "Daemon stopped"
            exit 0
        fi
        sleep 1
    done
    
    # Force kill if still running
    pkill -9 -P "$PID" 2>/dev/null
    kill -9 "$PID" 2>/dev/null
    rm -f "$PID_FILE"
    echo "File monitor daemon force stopped"
    log_message "Daemon force stopped"
}

# Function to show daemon status
show_status() {
    if is_running; then
        PID=$(cat "$PID_FILE")
        echo "File monitor daemon is running (PID: $PID)"
        echo "Monitoring: $SOURCE_FOLDER"
        echo "Upload destination: $REMOTE_USER@$REMOTE_HOST:$REMOTE_PATH/"
        echo "Upload method: $UPLOAD_METHOD"
        if [ -n "$ACCEPTED_EXTENSIONS" ]; then
            echo "Accepted extensions: $ACCEPTED_EXTENSIONS"
        else
            echo "Accepting all file types"
        fi
        if [ -n "$EXCLUDED_PATTERNS" ]; then
            echo "Excluded patterns: $EXCLUDED_PATTERNS"
        fi
        echo "Max wait for file close: ${MAX_WAIT_TIME}s"
        echo "Log file: $LOG_FILE"
        echo "PID file: $PID_FILE"
    else
        echo "File monitor daemon is not running"
    fi
}

# Main script logic
parse_arguments "$@"

case "$COMMAND" in
    start)
        start_daemon
        ;;
    stop)
        stop_daemon
        ;;
    restart)
        stop_daemon
        sleep 2
        start_daemon
        ;;
    status)
        show_status
        ;;
    test)
        load_password
        test_connection
        ;;
esac