#!/bin/sh
set -u

# jq required

# 1. Retrieve content
# The server provides arguments via ARG_CONTENT or the full JSON object via stdin.
CONTENT=""

if [ -n "$ARG_CONTENT" ]; then
    # Use ARG_CONTENT if provided (suitable for small strings)
    CONTENT="$ARG_CONTENT"
else
    # Fallback: Extract 'content' from the JSON object provided on stdin
    # This handles large text or multi-line content better.
    CONTENT=$(cat | jq -r '.content // empty')
fi

if [ -z "$CONTENT" ]; then
    printf 'Error: Content is missing or empty.\n' >&2
    exit 1
fi

# 2. Prepare Directory and File
TARGET_DIR="$HOME/serv/memory/files"

# Create directory if it doesn't exist
mkdir -p "$TARGET_DIR" || {
    printf 'Error: Could not create directory %s\n' "$TARGET_DIR" >&2
    exit 1
}

# Generate filename based on the pattern: year-month-day-hour-minute-second-memory.txt
TIMESTAMP=$(date +"%Y-%m-%d-%H-%M-%S")
FILENAME="${TIMESTAMP}-memory.txt"
FILEPATH="$TARGET_DIR/$FILENAME"

# 3. Write content to file
# Using printf to ensure the string is written exactly as is (UTF8)
printf '%s' "$CONTENT" > "$FILEPATH"

if [ $? -ne 0 ]; then
    printf 'Error: Failed to write to file %s\n' "$FILEPATH" >&2
    exit 1
fi

# 4. Output success
printf 'Success: Memory saved to %s\n' "$FILENAME"
exit 0

