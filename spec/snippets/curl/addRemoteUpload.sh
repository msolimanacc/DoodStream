curl -sS -G "https://doodapi.co/api/upload/url" \
  --data-urlencode "key=$DOODSTREAM_API_KEY" \
  --data-urlencode "url=https://example.org/video.mp4" \
  --data-urlencode "fld_id=0" \
  --data-urlencode "new_title=Sample Video"
