import os
from doodstream_sdk import DoodStreamClient

with DoodStreamClient(api_key=os.environ["DOODSTREAM_API_KEY"]) as client:
    ok = client.files.rename("FILE_CODE", "New Video Title")
    print(ok)
