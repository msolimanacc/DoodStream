import os
from doodstream_sdk import DoodStreamClient

with DoodStreamClient(api_key=os.environ["DOODSTREAM_API_KEY"]) as client:
    contents = client.folders.list(folder_id="0", only_folders=False)
    print(contents)
