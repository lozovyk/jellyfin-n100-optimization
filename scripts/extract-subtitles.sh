#!/bin/bash

# Subtitle extraction script for MKV files
# Usage: extract-subtitles.sh [path to file or directory]

LOG_FILE="/var/log/jellyfin/subtitle-extraction.log"
PROCESSED_FILE="/var/lib/jellyfin/.subtitle-extraction-processed"

# Create log directory if it doesn't exist
mkdir -p "$(dirname "$LOG_FILE")"

# Create processed files list if it doesn't exist
touch "$PROCESSED_FILE"

# Logging function
log() {
    echo "[$(date +"%Y-%m-%d %H:%M:%S")] $1" | tee -a "$LOG_FILE"
}

# Extract subtitles from a single file
extract_from_file() {
    local file="$1"
    local dir=$(dirname "$file")
    local base=$(basename "$file" .mkv)

    # Check if file was already processed
    if grep -Fxq "$file" "$PROCESSED_FILE"; then
        return 0
    fi

    log "Processing: $file"

    # Get list of subtitle tracks
    local tracks=$(mkvmerge -i "$file" 2>/dev/null | grep "subtitles" | grep -oP "Track ID \K[0-9]+")

    if [ -z "$tracks" ]; then
        log "  No subtitles found"
        echo "$file" >> "$PROCESSED_FILE"
        return 0
    fi

    # Extract each track
    local extracted=0
    for track in $tracks; do
        # Get track language
        local lang=$(mkvmerge -i "$file" 2>/dev/null | grep "Track ID $track" | grep -oP "language:\K[a-z]+" || echo "und")

        # Determine subtitle format
        local format=$(mkvmerge -i "$file" 2>/dev/null | grep "Track ID $track" | grep -oP "SubStationAlpha|SubRip|HDMV PGS" || echo "srt")

        # Determine file extension
        local ext="srt"
        case "$format" in
            "SubStationAlpha") ext="ass" ;;
            "SubRip") ext="srt" ;;
            "HDMV PGS") ext="sup" ;;
        esac

        # Output filename
        local output="$dir/$base.$lang.$ext"

        # Skip if file already exists
        if [ -f "$output" ]; then
            log "  Subtitle already exists: $output"
            continue
        fi

        # Extract subtitles
        if mkvextract tracks "$file" $track:"$output" 2>/dev/null; then
            log "  Extracted: $output"
            extracted=$((extracted + 1))

            # Convert ASS to SRT for better compatibility
            if [ "$ext" = "ass" ]; then
                local srt_output="$dir/$base.$lang.srt"
                if [ ! -f "$srt_output" ]; then
                    if ffmpeg -i "$output" "$srt_output" -y 2>/dev/null; then
                        log "  Converted to SRT: $srt_output"
                    fi
                fi
            fi
        else
            log "  Failed to extract track $track"
        fi
    done

    if [ $extracted -gt 0 ]; then
        log "  Extracted $extracted subtitle track(s)"
    fi

    # Add file to processed list
    echo "$file" >> "$PROCESSED_FILE"
}

# Main logic
main() {
    local target="${1:-/media}"

    log "Starting subtitle extraction for: $target"

    if [ -f "$target" ]; then
        # Process single file
        extract_from_file "$target"
    else
        # Process all MKV files in directory
        local count=0
        while IFS= read -r -d "" file; do
            extract_from_file "$file"
            count=$((count + 1))

            # Pause every 10 files to avoid system overload
            if [ $((count % 10)) -eq 0 ]; then
                sleep 2
            fi
        done < <(find "$target" -name "*.mkv" -print0)

        log "Processed $count files"
    fi

    log "Subtitle extraction completed"
}

# Run
main "$@"
