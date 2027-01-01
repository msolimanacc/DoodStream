use doodstream_sdk::{DoodStreamClient, DoodStreamError};

#[tokio::main]
async fn main() -> Result<(), DoodStreamError> {
    let api_key = std::env::var("DOODSTREAM_API_KEY").expect("DOODSTREAM_API_KEY must be set");
    let client = DoodStreamClient::new(api_key)?;

    let uploaded = client
        .upload()
        .upload_file_from_path("video.mp4", Some("0"))
        .await?;
    println!("{}", uploaded[0].file_code);
    Ok(())
}
