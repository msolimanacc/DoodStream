import os
from doodstream_sdk import DoodStreamClient

with DoodStreamClient(api_key=os.environ["DOODSTREAM_API_KEY"]) as client:
    ok = client.files.move("FILE_CODE", "0")
    print(ok)
