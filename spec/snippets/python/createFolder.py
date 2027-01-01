import os
from doodstream_sdk import DoodStreamClient

with DoodStreamClient(api_key=os.environ["DOODSTREAM_API_KEY"]) as client:
    folder = client.folders.create("My Folder", parent_id="0")
    print(folder.folder_id)
