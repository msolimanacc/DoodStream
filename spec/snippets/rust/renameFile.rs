use doodstream_sdk::{DoodStreamClient, DoodStreamError};

#[tokio::main]
async fn main() -> Result<(), DoodStreamError> {
    let api_key = std::env::var("DOODSTREAM_API_KEY").expect("DOODSTREAM_API_KEY must be set");
    let client = DoodStreamClient::new(api_key)?;

    let ok = client.files().rename("FILE_CODE", "New Video Title").await?;
    println!("{ok}");
    Ok(())
}
