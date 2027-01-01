defmodule DoodStreamSDK.Domain.AccountInfo do
  @moduledoc "Normalized response model for `GET /account/info`."

  @type t :: %__MODULE__{
          email: String.t(),
          balance: String.t(),
          storage_used: integer(),
          storage_left: integer() | nil,
          is_storage_unlimited: boolean(),
          premium_expire: String.t() | nil
        }

  @enforce_keys [:email, :balance, :storage_used, :is_storage_unlimited]
  defstruct [:email, :balance, :storage_used, :storage_left, :is_storage_unlimited, :premium_expire]
end

defmodule DoodStreamSDK.Domain.AccountStat do
  @moduledoc "Normalized daily earning statistic entry for `GET /account/stats`."

  @type t :: %__MODULE__{
          day: String.t(),
          views: integer(),
          downloads: integer(),
          profit_views: String.t(),
          profit_total: String.t()
        }

  @enforce_keys [:day, :views, :downloads, :profit_views, :profit_total]
  defstruct [:day, :views, :downloads, :profit_views, :profit_total]
end

defmodule DoodStreamSDK.Domain.DmcaItem do
  @moduledoc "Normalized DMCA takedown item for `GET /dmca/list`."

  @type t :: %__MODULE__{
          file_code: String.t(),
          fld_id: String.t(),
          protected_download: String.t(),
          protected_embed: String.t(),
          reported_on: String.t(),
          disabled_on: String.t()
        }

  @enforce_keys [:file_code, :fld_id, :protected_download, :protected_embed, :reported_on, :disabled_on]
  defstruct [:file_code, :fld_id, :protected_download, :protected_embed, :reported_on, :disabled_on]
end

defmodule DoodStreamSDK.Domain.UploadedFile do
  @moduledoc "Normalized uploaded video metadata for `POST /upload/{node}`."

  @type t :: %__MODULE__{
          file_code: String.t(),
          title: String.t(),
          status: integer(),
          size: integer(),
          length: integer(),
          canplay: boolean(),
          download_url: String.t(),
          single_img: String.t(),
          splash_img: String.t(),
          protected_embed: String.t(),
          protected_download: String.t(),
          uploaded: String.t()
        }

  @enforce_keys [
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
  ]
  defstruct [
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
  ]
end

defmodule DoodStreamSDK.Domain.ClonedFile do
  @moduledoc "Normalized cloned file metadata for `GET /file/clone`."

  @type t :: %__MODULE__{
          file_code: String.t(),
          embed_url: String.t(),
          download_url: String.t(),
          protected_embed: String.t(),
          protected_download: String.t()
        }

  @enforce_keys [:file_code, :embed_url, :download_url, :protected_embed, :protected_download]
  defstruct [:file_code, :embed_url, :download_url, :protected_embed, :protected_download]
end

defmodule DoodStreamSDK.Domain.RemoteUploadAddResult do
  @moduledoc "Normalized response model for `GET /upload/url`."

  @type t :: %__MODULE__{
          file_code: String.t(),
          new_title: String.t(),
          total_slots: integer(),
          used_slots: integer()
        }

  @enforce_keys [:file_code, :new_title, :total_slots, :used_slots]
  defstruct [:file_code, :new_title, :total_slots, :used_slots]
end

defmodule DoodStreamSDK.Domain.RemoteUploadItem do
  @moduledoc "Normalized queue entry for `GET /urlupload/list` and `GET /urlupload/status`."

  @type t :: %__MODULE__{
          file_code: String.t(),
          folder_id: String.t(),
          remote_url: String.t(),
          status: String.t(),
          bytes_downloaded: integer(),
          bytes_total: integer(),
          created: String.t()
        }

  @enforce_keys [:file_code, :folder_id, :remote_url, :status, :bytes_downloaded, :bytes_total, :created]
  defstruct [:file_code, :folder_id, :remote_url, :status, :bytes_downloaded, :bytes_total, :created]
end

defmodule DoodStreamSDK.Domain.RemoteUploadSlots do
  @moduledoc "Normalized slot quota for `GET /urlupload/slots`."

  @type t :: %__MODULE__{
          total_slots: integer(),
          used_slots: integer()
        }

  @enforce_keys [:total_slots, :used_slots]
  defstruct [:total_slots, :used_slots]
end

defmodule DoodStreamSDK.Domain.RemoteUploadActionResult do
  @moduledoc "Normalized envelope acknowledgement for `GET /urlupload/actions`."

  @type t :: %__MODULE__{
          msg: String.t(),
          status: integer(),
          server_time: String.t() | nil
        }

  @enforce_keys [:msg, :status]
  defstruct [:msg, :status, :server_time]
end

defmodule DoodStreamSDK.Domain.FolderCreateResult do
  @moduledoc "Normalized result for `GET /folder/create`."

  @type t :: %__MODULE__{fld_id: String.t()}

  @enforce_keys [:fld_id]
  defstruct [:fld_id]
end

defmodule DoodStreamSDK.Domain.FolderItem do
  @moduledoc "Normalized folder entry inside `GET /folder/list`."

  @type t :: %__MODULE__{
          name: String.t(),
          code: String.t(),
          fld_id: String.t()
        }

  @enforce_keys [:name, :code, :fld_id]
  defstruct [:name, :code, :fld_id]
end

defmodule DoodStreamSDK.Domain.FileListItem do
  @moduledoc """
  Normalized file entry for `GET /folder/list`, `GET /file/list`, and `GET /search/videos`.

  Upstream JSON key `"public"` is mapped to `:is_public`.
  """

  @type t :: %__MODULE__{
          file_code: String.t(),
          title: String.t(),
          fld_id: String.t(),
          download_url: String.t(),
          single_img: String.t(),
          canplay: boolean(),
          length: integer(),
          views: integer(),
          uploaded: String.t(),
          is_public: boolean()
        }

  @enforce_keys [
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
  ]
  defstruct [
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
  ]
end

defmodule DoodStreamSDK.Domain.FolderListResult do
  @moduledoc "Normalized response model for `GET /folder/list`."

  alias DoodStreamSDK.Domain.FileListItem
  alias DoodStreamSDK.Domain.FolderItem

  @type t :: %__MODULE__{
          folders: [FolderItem.t()],
          files: [FileListItem.t()]
        }

  defstruct folders: [], files: []
end

defmodule DoodStreamSDK.Domain.FileListPage do
  @moduledoc "Normalized paginated response model for `GET /file/list`."

  alias DoodStreamSDK.Domain.FileListItem

  @type t :: %__MODULE__{
          total_pages: integer(),
          results: integer(),
          results_total: integer(),
          files: [FileListItem.t()]
        }

  @enforce_keys [:total_pages, :results, :results_total]
  defstruct [:total_pages, :results, :results_total, files: []]
end

defmodule DoodStreamSDK.Domain.FileStatusItem do
  @moduledoc "Normalized availability entry for `GET /file/check`."

  @type t :: %__MODULE__{
          file_code: String.t(),
          status: String.t()
        }

  @enforce_keys [:file_code, :status]
  defstruct [:file_code, :status]
end

defmodule DoodStreamSDK.Domain.FileInfoItem do
  @moduledoc "Normalized detailed metadata entry for `GET /file/info`."

  @type t :: %__MODULE__{
          file_code: String.t(),
          title: String.t(),
          status: integer(),
          size: integer(),
          length: integer(),
          views: integer(),
          canplay: boolean(),
          single_img: String.t(),
          splash_img: String.t(),
          protected_embed: String.t(),
          protected_download: String.t(),
          uploaded: String.t(),
          last_view: String.t() | nil
        }

  @enforce_keys [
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
    :uploaded
  ]
  defstruct [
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
  ]
end

defmodule DoodStreamSDK.Domain.FileImageItem do
  @moduledoc "Normalized snapshot, thumbnail, and splash image URLs for `GET /file/image`."

  @type t :: %__MODULE__{
          file_code: String.t(),
          title: String.t(),
          status: integer(),
          single_img: String.t(),
          thumb_img: String.t(),
          splash_img: String.t()
        }

  @enforce_keys [:file_code, :title, :status, :single_img, :thumb_img, :splash_img]
  defstruct [:file_code, :title, :status, :single_img, :thumb_img, :splash_img]
end

defmodule DoodStreamSDK.Domain.SubtitleTrack do
  @moduledoc "Remote subtitle track definition used by `DoodStreamSDK.Extras`."

  @type t :: %__MODULE__{
          file_url: String.t(),
          label: String.t()
        }

  @enforce_keys [:file_url, :label]
  defstruct [:file_url, :label]
end

defmodule DoodStreamSDK.Domain.EmbedUrlOptions do
  @moduledoc "Options struct for `DoodStreamSDK.Extras.build_embed_url/3`."

  alias DoodStreamSDK.Domain.SubtitleTrack

  @type t :: %__MODULE__{
          poster_url: String.t() | nil,
          subtitles: [SubtitleTrack.t()] | nil,
          subtitle_json_url: String.t() | nil
        }

  defstruct poster_url: nil, subtitles: nil, subtitle_json_url: nil
end

defmodule DoodStreamSDK.Domain.MultipartUpload do
  @moduledoc """
  Describes a streaming multipart file upload source.

  When `replayable` is `true`, `source` is a 0-arity function returning a fresh
  `Enumerable` of binary chunks on each attempt. When `replayable` is `false`,
  `source` is a single-pass `Enumerable` that is never buffered or retried.
  """

  @type t :: %__MODULE__{
          source: Enumerable.t() | (-> Enumerable.t()),
          filename: String.t(),
          content_type: String.t(),
          replayable: boolean()
        }

  @enforce_keys [:source, :filename, :content_type, :replayable]
  defstruct [:source, :filename, :content_type, :replayable]
end

defmodule DoodStreamSDK.Domain.RawResponse do
  @moduledoc "Transport-agnostic HTTP response value passed between transports and parsers."

  @type t :: %__MODULE__{
          status: integer(),
          body: binary(),
          retry_after: String.t() | nil
        }

  @enforce_keys [:status, :body]
  defstruct [:status, :body, :retry_after]
end
