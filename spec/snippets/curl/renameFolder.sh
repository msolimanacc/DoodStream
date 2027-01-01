curl -sS -G "https://doodapi.co/api/folder/rename" \
  --data-urlencode "key=$DOODSTREAM_API_KEY" \
  --data-urlencode "fld_id=FOLDER_ID" \
  --data-urlencode "name=Renamed Folder"
