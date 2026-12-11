#!/bin/sh
set -u

# jq required

# 1. Parameter extraction
FILE_PATH=""
if [ -n "$ARG_PATH" ]; then
    FILE_PATH="$ARG_PATH"
else
    FILE_PATH=$(cat | jq -r '.path // empty')
fi

# Validate input
if [ -z "$FILE_PATH" ]; then
    printf 'Error: Path parameter is missing.\n' >&2
    exit 1
fi

# 2. Check if file exists and is a regular file
if [ ! -f "$FILE_PATH" ]; then
    printf 'Error: File does not exist or is not a regular file: %s\n' "$FILE_PATH" >&2
    exit 1
fi

# 3. Check if file is readable
if [ ! -r "$FILE_PATH" ]; then
    printf 'Error: File is not readable: %s\n' "$FILE_PATH" >&2
    exit 1
fi

# 4. Output content to stdout
# We use cat to stream the entire file content.
# Note: If the file exceeds 1 MiB, the server will terminate the process.
cat "$FILE_PATH"

if [ $? -ne 0 ]; then
    printf 'Error: Failed to read file content.\n' >&2
    exit 1
fi

exit 0

