import os
from doodstream_sdk import DoodStreamClient

with DoodStreamClient(api_key=os.environ["DOODSTREAM_API_KEY"]) as client:
    statuses = client.remote_upload.get_status("FILE_CODE")
    print(statuses)
