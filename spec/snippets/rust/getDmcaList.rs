use doodstream_sdk::{DoodStreamClient, DoodStreamError, DmcaListOptions};

#[tokio::main]
async fn main() -> Result<(), DoodStreamError> {
    let api_key = std::env::var("DOODSTREAM_API_KEY").expect("DOODSTREAM_API_KEY must be set");
    let client = DoodStreamClient::new(api_key)?;

    let items = client
        .account()
        .get_dmca_list(Some(DmcaListOptions {
            per_page: Some(500),
            page: Some(1),
        }))
        .await?;
    println!("{items:?}");
    Ok(())
}
