# frozen_string_literal: true

module DoodStreamSDK
  AccountInfo = Data.define(
    :email,
    :balance,
    :storage_used,
    :storage_left,
    :is_storage_unlimited,
    :premium_expire
  )

  AccountStat = Data.define(
    :day,
    :views,
    :downloads,
    :profit_views,
    :profit_total
  )

  DmcaItem = Data.define(
    :file_code,
    :fld_id,
    :protected_download,
    :protected_embed,
    :reported_on,
    :disabled_on
  )

  UploadedFile = Data.define(
    :file_code,
    :title,
    :status,
    :size,
    :length,
    :canplay,
    :download_url,
    :single_img,
    :splash_img,
    :protected_embed,
    :protected_download,
    :uploaded
  )

  ClonedFile = Data.define(
    :file_code,
    :embed_url,
    :download_url,
    :protected_embed,
    :protected_download
  )

  RemoteUploadAddResult = Data.define(
    :file_code,
    :new_title,
    :total_slots,
    :used_slots
  )

  RemoteUploadItem = Data.define(
    :file_code,
    :folder_id,
    :remote_url,
    :status,
    :bytes_downloaded,
    :bytes_total,
    :created
  )

  RemoteUploadSlots = Data.define(
    :total_slots,
    :used_slots
  )

  RemoteUploadActionResult = Data.define(
    :msg,
    :status,
    :server_time
  )

  FolderCreateResult = Data.define(
    :fld_id
  )

  FolderItem = Data.define(
    :name,
    :code,
    :fld_id
  )

  FileListItem = Data.define(
    :file_code,
    :title,
    :fld_id,
    :download_url,
    :single_img,
    :canplay,
    :length,
    :views,
    :uploaded,
    :is_public
  )

  FolderListResult = Data.define(
    :folders,
    :files
  ) do
    def initialize(folders:, files:)
      super(folders: folders.freeze, files: files.freeze)
    end
  end

  FileListPage = Data.define(
    :total_pages,
    :results,
    :results_total,
    :files
  ) do
    def initialize(total_pages:, results:, results_total:, files:)
      super(total_pages: total_pages, results: results, results_total: results_total, files: files.freeze)
    end
  end

  FileStatusItem = Data.define(
    :file_code,
    :status
  )

  FileInfoItem = Data.define(
    :file_code,
    :title,
    :status,
    :size,
    :length,
    :views,
    :canplay,
    :single_img,
    :splash_img,
    :protected_embed,
    :protected_download,
    :uploaded,
    :last_view
  )

  FileImageItem = Data.define(
    :file_code,
    :title,
    :status,
    :single_img,
    :thumb_img,
    :splash_img
  )

  SubtitleTrack = Data.define(
    :file_url,
    :label
  )

  EmbedUrlOptions = Data.define(
    :poster_url,
    :subtitles,
    :subtitle_json_url
  ) do
    def initialize(poster_url: nil, subtitles: nil, subtitle_json_url: nil)
      super(poster_url: poster_url, subtitles: subtitles&.freeze, subtitle_json_url: subtitle_json_url)
    end
  end
end
