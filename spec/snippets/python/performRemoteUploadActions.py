import os
from doodstream_sdk import DoodStreamClient

with DoodStreamClient(api_key=os.environ["DOODSTREAM_API_KEY"]) as client:
    result = client.remote_upload.perform_actions(restart_errors=True)
    print(result)
