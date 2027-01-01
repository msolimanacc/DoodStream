use doodstream_sdk::{DoodStreamClient, DoodStreamError};

#[tokio::main]
async fn main() -> Result<(), DoodStreamError> {
    let api_key = std::env::var("DOODSTREAM_API_KEY").expect("DOODSTREAM_API_KEY must be set");
    let client = DoodStreamClient::new(api_key)?;

    let server = client.upload().get_upload_server().await?;
    println!("{}", server.url);
    Ok(())
}
