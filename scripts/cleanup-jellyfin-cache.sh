#!/bin/bash

# Cleanup old Jellyfin transcoding cache files
# Run every hour to prevent tmpfs from filling up

CACHE_DIR="/var/cache/jellyfin/transcodes"
LOG_FILE="/var/log/jellyfin/cache-cleanup.log"

# Create log directory if it doesn't exist
mkdir -p $(dirname "$LOG_FILE")

log() {
    echo "[$(date +"%Y-%m-%d %H:%M:%S")] $1" | tee -a "$LOG_FILE"
}

# Delete files older than 10 minutes
if [ -d "$CACHE_DIR" ]; then
    log "Starting cache cleanup..."
    
    # Count files before
    before=$(find "$CACHE_DIR" -type f | wc -l)
    
    # Delete old files
    find "$CACHE_DIR" -type f -mmin +10 -delete
    
    # Count files after
    after=$(find "$CACHE_DIR" -type f | wc -l)
    deleted=$((before - after))
    
    # Check disk usage
    usage=$(df -h "$CACHE_DIR" | tail -1 | awk '{print $5}' | sed 's/%//')
    
    log "Cleanup completed: deleted $deleted files, $after files remaining, tmpfs usage: ${usage}%"
else
    log "Cache directory does not exist: $CACHE_DIR"
fi
