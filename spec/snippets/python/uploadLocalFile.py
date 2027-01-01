import os
from doodstream_sdk import DoodStreamClient

with DoodStreamClient(api_key=os.environ["DOODSTREAM_API_KEY"]) as client:
    uploaded = client.upload.upload_file("video.mp4", folder_id="0")
    print(uploaded[0].file_code)
