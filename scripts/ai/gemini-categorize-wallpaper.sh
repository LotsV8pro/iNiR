#!/usr/bin/env bash

if [[ -z "$1" ]]; then
    echo "Usage: $0 <image_path> [model] [prompt]"
    echo "Tip: set GEMINI_WALLPAPER_MODEL and/or GEMINI_WALLPAPER_PROMPT to provide defaults."
    exit 1
fi

# Variables
SOURCE_IMG_PATH="$1"
MODEL="${2:-${GEMINI_WALLPAPER_MODEL:-gemini-2.0-flash}}" # We use the flash variant so it's fast
WALLPAPER_NAME="$(basename "$SOURCE_IMG_PATH")"
PROMPT="${3:-${GEMINI_WALLPAPER_PROMPT:-Categorize the wallpaper. Its file name is $WALLPAPER_NAME}}"
RESIZED_IMG_PATH="$(mktemp /tmp/opencode/wallpaper-XXXXXX.jpg)"
trap 'rm -f "$RESIZED_IMG_PATH"' EXIT

# Resize image for speed
magick "$SOURCE_IMG_PATH" -resize 200x -quality 50 "$RESIZED_IMG_PATH"

# Get API key
API_KEY=$(secret-tool lookup 'application' 'illogical-impulse' 2>/dev/null | jq -r '.apiKeys.gemini // empty')
if [[ -z "$API_KEY" || "$API_KEY" == "null" ]]; then
    echo "ERROR: Gemini API key not set." >&2
    exit 1
fi

# Encode image to base64
if [[ "$(base64 --version 2>&1)" = *"FreeBSD"* ]]; then
    B64FLAGS="--input"
else
    B64FLAGS="-w0"
fi
B64DATA="$(base64 $B64FLAGS $RESIZED_IMG_PATH)"
# echo $B64DATA

# Prepare request data.
# Built with jq, not string concatenation: PROMPT embeds the wallpaper's file name,
# and a name containing a quote or backslash (my "best" wall.jpg) produced malformed
# JSON, a 400 from the API, and a silent "null" written as the category.
payload=$(jq -n \
    --arg b64 "$B64DATA" \
    --arg prompt "$PROMPT" \
    '{
    "contents": [{
        "parts":[
            {
                "inline_data": {
                "mime_type":"image/jpeg",
                "data": $b64
                }
            },
            {"text": $prompt}
        ]
    }],
    "generationConfig": {
        "responseMimeType": "text/x.enum",
        "responseSchema": {
            "type": "string",
            "enum": [ "abstract", "anime", "city", "minimalist", "landscape", "plants", "person", "space" ]
        },
        "temperature": 0
    }
}')
# echo "$payload" | jq

# Make the request
response=$(curl --fail-with-body --connect-timeout 10 --max-time 60 \
"https://generativelanguage.googleapis.com/v1beta/models/${MODEL}:generateContent" \
-H "x-goog-api-key: $API_KEY" \
-H 'Content-Type: application/json' \
-X POST \
-d "$payload" 2>/dev/null) || { echo "ERROR: Gemini request failed." >&2; exit 1; }

# Write the result, failing instead of printing "null" on an error response.
echo "$response" | jq -er '.candidates[0].content.parts[0].text' 2>/dev/null || {
    echo "ERROR: unexpected Gemini response: $response" >&2
    exit 1
}
