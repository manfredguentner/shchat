#!/bin/sh
set -u

# jq required

# 1. Parameter extraction
QUERY=""
if [ -n "$ARG_QUERY" ]; then
    QUERY="$ARG_QUERY"
else
    QUERY=$(cat | jq -r '.query // empty')
fi

if [ -z "$QUERY" ]; then
    printf 'Error: Search query is missing.\n' >&2
    exit 1
fi

# 2. Setup paths
TARGET_DIR="$HOME/serv/memory/files"

if [ ! -d "$TARGET_DIR" ]; then
    # Create it if it doesn't exist, or just return empty if no files exist
    mkdir -p "$TARGET_DIR" 2>/dev/null
fi

# 3. Execute search
# -H: show filename, -i: ignore case, -F: fixed string (safer)
# We use -- to prevent the query from being interpreted as a flag
OUT=$(grep -HiF -- "$QUERY" "$TARGET_DIR"/* 2>/dev/null)
RC=$?

# grep Exit-Codes: 0 = match, 1 = no match, >=2 = error
if [ "$RC" -gt 1 ]; then
    printf 'Error occurred during grep search (Code %d)\n' "$RC" >&2
    exit 1
fi

if [ "$RC" -eq 1 ] || [ -z "$OUT" ]; then
    printf '{"results": []}\n'
    exit 0
fi

# 4. Format output for LLM using awk
# This takes the "path:line:text" format from grep and converts it to a JSON array.
# It handles escaping of quotes and backslashes in the text content.
printf '%s\n' "$OUT" | awk '
function json_escape(s,    t) {
    t = s
    gsub(/\\/, "\\\\", t)
    gsub(/"/, "\\\"", t)
    gsub(/\t/, "\\t", t)
    gsub(/\r/, "\\r", t)
    return t
}
BEGIN {
    printf "{\"results\":["
    first = 1
}
{
    # Split by first and second colon only
    c1 = index($0, ":")
    if (c1 == 0) next
    file = substr($0, 1, c1 - 1)
    rest = substr($0, c1 + 1)

    c2 = index(rest, ":")
    if (c2 == 0) next
    line = substr(rest, 1, c2 - 1)
    text = substr(rest, c2 + 1)

    if (!first) printf ","
    first = 0
    printf "{\"file\":\"%s\",\"line\":%s,\"text\":\"%s\"}", json_escape(file), line, json_escape(text)
}
END {
    printf "]}"
}
'
exit 0

