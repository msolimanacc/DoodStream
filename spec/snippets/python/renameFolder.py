import os
from doodstream_sdk import DoodStreamClient

with DoodStreamClient(api_key=os.environ["DOODSTREAM_API_KEY"]) as client:
    ok = client.folders.rename("FOLDER_ID", "Renamed Folder")
    print(ok)
