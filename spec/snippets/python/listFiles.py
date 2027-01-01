import os
from doodstream_sdk import DoodStreamClient

with DoodStreamClient(api_key=os.environ["DOODSTREAM_API_KEY"]) as client:
    page = client.files.list(page=1, per_page=100, folder_id="0")
    print(page)
