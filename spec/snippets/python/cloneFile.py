import os
from doodstream_sdk import DoodStreamClient

with DoodStreamClient(api_key=os.environ["DOODSTREAM_API_KEY"]) as client:
    cloned = client.upload.clone_file("FILE_CODE", folder_id="0")
    print(cloned.file_code)
