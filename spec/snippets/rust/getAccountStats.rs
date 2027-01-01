use doodstream_sdk::{DoodStreamClient, DoodStreamError, AccountStatsOptions};

#[tokio::main]
async fn main() -> Result<(), DoodStreamError> {
    let api_key = std::env::var("DOODSTREAM_API_KEY").expect("DOODSTREAM_API_KEY must be set");
    let client = DoodStreamClient::new(api_key)?;

    let stats = client
        .account()
        .get_stats(Some(AccountStatsOptions {
            last: Some(7),
            ..Default::default()
        }))
        .await?;
    println!("{stats:?}");
    Ok(())
}
