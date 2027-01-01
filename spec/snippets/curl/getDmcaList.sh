curl -sS -G "https://doodapi.co/api/dmca/list" \
  --data-urlencode "key=$DOODSTREAM_API_KEY" \
  --data-urlencode "per_page=500" \
  --data-urlencode "page=1"
