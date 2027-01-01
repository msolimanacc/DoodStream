import os
from doodstream_sdk import DoodStreamClient

with DoodStreamClient(api_key=os.environ["DOODSTREAM_API_KEY"]) as client:
    items = client.account.get_dmca_list(per_page=500, page=1)
    print(items)
