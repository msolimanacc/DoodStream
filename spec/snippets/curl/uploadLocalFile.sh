# Step 1: Fetch a dynamic CDN upload server URL
UPLOAD_SERVER_URL=$(curl -sS "https://doodapi.co/api/upload/server?key=$DOODSTREAM_API_KEY" | jq -r '.result')

# Step 2: Stream the local video via multipart/form-data
# Note: Upload server auth uses bare ?$DOODSTREAM_API_KEY plus the api_key form field.
curl -sS -X POST "$UPLOAD_SERVER_URL?$DOODSTREAM_API_KEY" \
  -F "api_key=$DOODSTREAM_API_KEY" \
  -F "file=@video.mp4" \
  -F "fld_id=0"
