import os
from doodstream_sdk import DoodStreamClient

with DoodStreamClient(api_key=os.environ["DOODSTREAM_API_KEY"]) as client:
    added = client.remote_upload.add(
        "https://example.org/video.mp4",
        folder_id="0",
        new_title="Sample Video",
    )
    print(added.file_code)
