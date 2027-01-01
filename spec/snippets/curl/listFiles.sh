curl -sS -G "https://doodapi.co/api/file/list" \
  --data-urlencode "key=$DOODSTREAM_API_KEY" \
  --data-urlencode "page=1" \
  --data-urlencode "per_page=100" \
  --data-urlencode "fld_id=0"
