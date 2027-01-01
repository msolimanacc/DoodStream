use doodstream_sdk::{DoodStreamClient, DoodStreamError, RemoteUploadActionOptions};

#[tokio::main]
async fn main() -> Result<(), DoodStreamError> {
    let api_key = std::env::var("DOODSTREAM_API_KEY").expect("DOODSTREAM_API_KEY must be set");
    let client = DoodStreamClient::new(api_key)?;

    let result = client
        .remote_upload()
        .perform_actions(RemoteUploadActionOptions {
            restart_errors: true,
            ..Default::default()
        })
        .await?;
    println!("{result:?}");
    Ok(())
}
