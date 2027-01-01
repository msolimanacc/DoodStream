curl -sS -G "https://doodapi.co/api/file/rename" \
  --data-urlencode "key=$DOODSTREAM_API_KEY" \
  --data-urlencode "file_code=FILE_CODE" \
  --data-urlencode "title=New Video Title"
