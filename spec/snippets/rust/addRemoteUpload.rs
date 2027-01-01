use doodstream_sdk::{DoodStreamClient, DoodStreamError, AddRemoteUploadOptions};

#[tokio::main]
async fn main() -> Result<(), DoodStreamError> {
    let api_key = std::env::var("DOODSTREAM_API_KEY").expect("DOODSTREAM_API_KEY must be set");
    let client = DoodStreamClient::new(api_key)?;

    let added = client
        .remote_upload()
        .add(
            "https://example.org/video.mp4",
            Some(AddRemoteUploadOptions {
                fld_id: Some("0".into()),
                new_title: Some("Sample Video".into()),
            }),
        )
        .await?;
    println!("{}", added.file_code);
    Ok(())
}
