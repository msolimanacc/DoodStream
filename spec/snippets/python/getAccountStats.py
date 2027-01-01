import os
from doodstream_sdk import DoodStreamClient

with DoodStreamClient(api_key=os.environ["DOODSTREAM_API_KEY"]) as client:
    stats = client.account.get_stats(last=7)
    print(stats)
