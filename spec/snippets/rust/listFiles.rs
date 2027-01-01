use doodstream_sdk::{DoodStreamClient, DoodStreamError, FileListOptions};

#[tokio::main]
async fn main() -> Result<(), DoodStreamError> {
    let api_key = std::env::var("DOODSTREAM_API_KEY").expect("DOODSTREAM_API_KEY must be set");
    let client = DoodStreamClient::new(api_key)?;

    let page = client
        .files()
        .list(Some(FileListOptions {
            page: Some(1),
            per_page: Some(100),
            fld_id: Some("0".into()),
            ..Default::default()
        }))
        .await?;
    println!("{page:?}");
    Ok(())
}
