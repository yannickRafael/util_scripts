# File Monitor and Upload Daemon

A robust bash daemon script that automatically monitors a directory for new files and uploads them to a remote server via SSH. Perfect for automated file synchronization, backup workflows, and data transfer pipelines.

## Features

- **Real-time Monitoring**: Uses `inotifywait` for instant file detection
- **Automatic Upload**: Supports both `rsync` and `scp` transfer methods
- **Secure Authentication**: Password-based SSH authentication with encrypted storage
- **Smart Filtering**: Extension-based and pattern-based file filtering
- **File Lock Detection**: Waits for files to be completely written before uploading
- **Comprehensive Logging**: Detailed logs with timestamps for all operations
- **Flexible Configuration**: Command-line flags for easy customization
- **Daemon Management**: Standard start/stop/restart/status commands

## Table of Contents

- [Prerequisites](#prerequisites)
- [Installation](#installation)
- [Configuration](#configuration)
- [Usage](#usage)
- [Command Reference](#command-reference)
- [Configuration Options](#configuration-options)
- [Examples](#examples)
- [Troubleshooting](#troubleshooting)
- [Security Considerations](#security-considerations)
- [FAQ](#faq)

## Prerequisites

### Required Packages

The script requires the following packages to be installed:

```bash
# Ubuntu/Debian
sudo apt-get update
sudo apt-get install inotify-tools lsof sshpass rsync

# CentOS/RHEL
sudo yum install inotify-tools lsof sshpass rsync

# Fedora
sudo dnf install inotify-tools lsof sshpass rsync
```

### System Requirements

- Linux operating system
- Root/sudo access
- SSH access to remote server
- Bash shell (version 4.0 or higher)

### Remote Server Requirements

- SSH server running and accessible
- Valid user account with write permissions to destination folder
- Destination folder must exist on remote server

## Installation

### 1. Download the Script

```bash
# Download to /usr/local/bin for system-wide access

# Or clone from repository
git clone https://github.com/yannickRafael/util_scripts.git
cd util_scripts/monitor_and_upload
sudo cp monitor_and_upload.sh /usr/local/bin/
```

### 2. Make Executable

```bash
sudo chmod +x /usr/local/bin/monitor_and_upload.sh
```

### 3. Create Required Directories

```bash
# Create source folder to monitor
sudo mkdir -p /path/to/monitor

# Create log directory (optional)
sudo mkdir -p /var/log/monitor_and_upload
```

### 4. Verify Installation

```bash
monitor_and_upload.sh --help
```

## Configuration

### Default Configuration

The script comes with default values that can be overridden via command-line flags:

| Parameter | Default Value | Description |
|-----------|---------------|-------------|
| Source Folder | `/path/to/monitor` | Directory to monitor for new files |
| Log File | `./monitor_and_upload.log` | Path to log file |
| PID File | `./monitor_and_upload.pid` | Path to PID file |
| Remote User | `user` | SSH username |
| Remote Host | `remote.server.ip` | SSH hostname or IP |
| Remote Path | `/remote/server/folder/to/upload` | Destination directory |
| Remote Port | `22` | SSH port |

### In-Script Configuration

Edit the script to modify these settings:

```bash
sudo nano /usr/local/bin/monitor_and_upload.sh
```

Key settings to customize:

```bash
# Upload method: "scp" or "rsync"
UPLOAD_METHOD="rsync"

# Accepted file extensions (space-separated, case-insensitive)
# Leave empty to accept ALL file types
ACCEPTED_EXTENSIONS="pdf"

# Filename patterns to EXCLUDE (space-separated, case-sensitive)
EXCLUDED_PATTERNS="tmp.* .* *~ *.tmp *.temp *.bak *.swp *.log"

# Maximum wait time for file to be closed (in seconds)
MAX_WAIT_TIME=30

# Check interval when waiting for file to be closed (in seconds)
CHECK_INTERVAL=2
```

### Password Setup

The script stores the SSH password securely in `/root/.monitor_and_upload_pass`:

**Option 1: Automatic (Recommended)**
- Simply run `monitor_and_upload.sh start` and you'll be prompted for the password
- The password is saved automatically with secure permissions

**Option 2: Manual**
```bash
echo "your_secure_password" | sudo tee /root/.monitor_and_upload_pass > /dev/null
sudo chmod 600 /root/.monitor_and_upload_pass
```

**Security Note**: The password file has 600 permissions (only root can read/write)

## Usage

### Basic Commands

```bash
# Start the daemon
sudo monitor_and_upload.sh start

# Stop the daemon
sudo monitor_and_upload.sh stop

# Restart the daemon
sudo monitor_and_upload.sh restart

# Check daemon status
sudo monitor_and_upload.sh status

# Test connection to remote server
sudo monitor_and_upload.sh test
```

### Using Custom Parameters

All commands support optional flags to override defaults:

```bash
# Start with custom source folder and remote host
sudo monitor_and_upload.sh start -s /home/uploads -h 192.168.1.100

# Start with multiple custom parameters
sudo monitor_and_upload.sh start \
    -s /var/data/uploads \
    -l /var/log/monitor_and_upload/app.log \
    -p /var/run/monitor_and_upload.pid \
    -u admin \
    -h 10.0.0.50 \
    -r /backups/incoming \
    -P 2222

# Test connection with custom settings
sudo monitor_and_upload.sh test -h 192.168.1.100 -u myuser -P 2222

# Check status with custom PID file
sudo monitor_and_upload.sh status -p /var/run/monitor_and_upload.pid
```

## Command Reference

### start

Starts the file monitor daemon.

```bash
sudo monitor_and_upload.sh start [OPTIONS]
```

**What it does:**
1. Validates source folder exists
2. Prompts for password if not set
3. Tests connection to remote server
4. Starts monitoring process in background
5. Creates PID file

**Example:**
```bash
sudo monitor_and_upload.sh start -s /home/data -h server.example.com
```

### stop

Stops the running daemon.

```bash
sudo monitor_and_upload.sh stop [OPTIONS]
```

**What it does:**
1. Checks if daemon is running
2. Gracefully terminates the process
3. Force kills if necessary after 10 seconds
4. Removes PID file

**Example:**
```bash
sudo monitor_and_upload.sh stop -p /var/run/custom.pid
```

### restart

Stops and starts the daemon.

```bash
sudo monitor_and_upload.sh restart [OPTIONS]
```

**Example:**
```bash
sudo monitor_and_upload.sh restart -s /new/path -h new.server.com
```

### status

Shows current daemon status.

```bash
sudo monitor_and_upload.sh status [OPTIONS]
```

**Output includes:**
- Running status and PID
- Monitored directory
- Remote destination
- Upload method
- File filters
- Log file location

**Example:**
```bash
sudo monitor_and_upload.sh status
```

### test

Tests connection to remote server without starting daemon.

```bash
sudo monitor_and_upload.sh test [OPTIONS]
```

**What it does:**
1. Loads password from file
2. Tests SSH connection
3. Verifies remote path accessibility

**Example:**
```bash
sudo monitor_and_upload.sh test -h 192.168.1.100 -u admin
```

## Configuration Options

### Command-line Flags

| Flag | Long Form | Description | Example |
|------|-----------|-------------|---------|
| `-s` | `--source` | Source folder to monitor | `-s /home/uploads` |
| `-l` | `--log` | Log file path | `-l /var/log/monitor.log` |
| `-p` | `--pid` | PID file path | `-p /var/run/monitor.pid` |
| `-u` | `--user` | Remote SSH username | `-u admin` |
| `-h` | `--host` | Remote hostname/IP | `-h 192.168.1.100` |
| `-r` | `--remote-path` | Remote destination path | `-r /backups/data` |
| `-P` | `--port` | Remote SSH port | `-P 2222` |

### File Filtering

#### Accepted Extensions

Control which file types are uploaded:

```bash
# Accept only PDF files
ACCEPTED_EXTENSIONS="pdf"

# Accept multiple file types
ACCEPTED_EXTENSIONS="pdf doc docx jpg png"

# Accept ALL file types
ACCEPTED_EXTENSIONS=""
```

**Note:** Extension matching is case-insensitive (both `.PDF` and `.pdf` will match)

#### Excluded Patterns

Skip files matching specific patterns:

```bash
EXCLUDED_PATTERNS="tmp.* .* *~ *.tmp *.temp *.bak *.swp *.log"
```

**Common patterns:**
- `tmp.*` - Files starting with "tmp."
- `.*` - Hidden files (starting with dot)
- `*~` - Backup files
- `*.tmp` - Temporary files

### Upload Methods

#### rsync (Default, Recommended)

```bash
UPLOAD_METHOD="rsync"
```

**Advantages:**
- Resumes interrupted transfers
- Shows progress
- More efficient for large files
- Handles network interruptions better

#### scp

```bash
UPLOAD_METHOD="scp"
```

**Advantages:**
- Simpler
- Faster for small files
- More widely available

## Examples

### Example 1: Basic Setup for PDF Monitoring

Monitor `/home/scanner/output` and upload PDF files to remote backup server:

```bash
sudo monitor_and_upload.sh start \
    -s /home/scanner/output \
    -h backup.company.com \
    -u backupuser \
    -r /backups/scanned-docs \
    -l /var/log/scanner_upload.log
```

### Example 2: Multiple File Types

Accept images and documents:

```bash
# Edit script
ACCEPTED_EXTENSIONS="jpg jpeg png pdf doc docx"

# Start daemon
sudo monitor_and_upload.sh start -s /home/uploads -h fileserver.local
```

### Example 3: High-Security Environment

Using non-standard SSH port:

```bash
sudo monitor_and_upload.sh start \
    -s /secure/data \
    -h 10.0.0.100 \
    -P 2222 \
    -u secureuser \
    -r /encrypted/storage
```

### Example 4: Production Setup with Systemd

Create a systemd service for automatic startup:

```bash
sudo nano /etc/systemd/system/file-monitor.service
```

```ini
[Unit]
Description=File Monitor and Upload Daemon
After=network.target

[Service]
Type=forking
ExecStart=/usr/local/bin/monitor_and_upload.sh start -s /home/uploads -h server.com -u admin
ExecStop=/usr/local/bin/monitor_and_upload.sh stop
PIDFile=/var/run/monitor_and_upload.pid
Restart=on-failure
RestartSec=10

[Install]
WantedBy=multi-user.target
```

Enable and start:
```bash
sudo systemctl daemon-reload
sudo systemctl enable file-monitor
sudo systemctl start file-monitor
sudo systemctl status file-monitor
```

## Troubleshooting

### Common Issues

#### 1. "inotifywait is not installed"

**Solution:**
```bash
sudo apt-get install inotify-tools
```

#### 2. "Connection failed"

**Possible causes:**
- Wrong password
- Firewall blocking SSH
- SSH service not running
- Wrong hostname/IP

**Debug steps:**
```bash
# Test connection manually
ssh -p 22 user@remote.host

# Check if host is reachable
ping remote.host

# Verify SSH service
sudo systemctl status ssh
```

#### 3. "Remote path is not accessible"

**Solution:**
```bash
# Login to remote server and check permissions
ssh user@remote.host
ls -ld /remote/path
# Should show write permissions for your user
```

#### 4. Files not being uploaded

**Check:**
1. Daemon is running: `sudo monitor_and_upload.sh status`
2. Files match accepted extensions
3. Files don't match excluded patterns
4. Check log file: `tail -f /path/to/monitor_and_upload.log`

#### 5. "Permission denied" for log file

**Solution:**
```bash
# Create log directory with proper permissions
sudo mkdir -p /var/log/monitor_and_upload
sudo touch /var/log/monitor_and_upload/monitor.log
sudo chmod 644 /var/log/monitor_and_upload/monitor.log
```

### Viewing Logs

```bash
# View entire log
cat /path/to/monitor_and_upload.log

# Follow log in real-time
tail -f /path/to/monitor_and_upload.log

# View last 50 lines
tail -n 50 /path/to/monitor_and_upload.log

# Search for errors
grep "ERROR" /path/to/monitor_and_upload.log

# Search for successful uploads
grep "SUCCESS" /path/to/monitor_and_upload.log
```

### Debug Mode

Enable verbose logging by modifying the script:

```bash
# Add to process_file function
set -x  # Enable debug mode
# ... existing code ...
set +x  # Disable debug mode
```

## Security Considerations

### Password Security

**Good Practices:**
- Password stored in `/root/.monitor_and_upload_pass` with 600 permissions
- Only root can read the password file
- Password never appears in process list or logs

**Avoid:**
- Storing password in the script itself
- Using weak passwords
- Sharing password files

### SSH Security

**Recommendations:**
1. Use strong passwords (12+ characters, mixed case, numbers, symbols)
2. Consider using SSH keys instead (requires script modification)
3. Use non-standard SSH ports
4. Enable SSH rate limiting
5. Use fail2ban to prevent brute force attacks

### File Permissions

```bash
# Script permissions
sudo chmod 755 /usr/local/bin/monitor_and_upload.sh

# Password file permissions (critical!)
sudo chmod 600 /root/.monitor_and_upload_pass

# Log file permissions
sudo chmod 644 /var/log/monitor_and_upload.log

# PID file permissions
sudo chmod 644 /var/run/monitor_and_upload.pid
```

### Network Security

- Use VPN for remote connections over internet
- Consider setting up SSH tunneling for additional security
- Use firewall rules to restrict SSH access
- Enable SSH connection logging on remote server

## FAQ

### Q: Can I monitor multiple directories?

**A:** Not directly. Run multiple instances with different PID files:

```bash
sudo monitor_and_upload.sh start -s /dir1 -p /var/run/monitor1.pid
sudo monitor_and_upload.sh start -s /dir2 -p /var/run/monitor2.pid
```

### Q: What happens if the network connection drops?

**A:** The upload will fail and be logged as an error. The file r