curl -sS -G "https://doodapi.co/api/folder/list" \
  --data-urlencode "key=$DOODSTREAM_API_KEY" \
  --data-urlencode "fld_id=0" \
  --data-urlencode "only_folders=0"
