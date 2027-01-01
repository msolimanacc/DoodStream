use doodstream_sdk::{DoodStreamClient, DoodStreamError, FolderListOptions};

#[tokio::main]
async fn main() -> Result<(), DoodStreamError> {
    let api_key = std::env::var("DOODSTREAM_API_KEY").expect("DOODSTREAM_API_KEY must be set");
    let client = DoodStreamClient::new(api_key)?;

    let contents = client
        .folders()
        .list(Some(FolderListOptions {
            fld_id: Some("0".into()),
            only_folders: false,
        }))
        .await?;
    println!("{contents:?}");
    Ok(())
}
