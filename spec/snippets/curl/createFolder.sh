curl -sS -G "https://doodapi.co/api/folder/create" \
  --data-urlencode "key=$DOODSTREAM_API_KEY" \
  --data-urlencode "name=My Folder" \
  --data-urlencode "parent_id=0"
