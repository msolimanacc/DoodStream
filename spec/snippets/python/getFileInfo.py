import os
from doodstream_sdk import DoodStreamClient

with DoodStreamClient(api_key=os.environ["DOODSTREAM_API_KEY"]) as client:
    info = client.files.get_info("FILE_CODE")
    print(info)
