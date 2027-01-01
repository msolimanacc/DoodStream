package domain

// ResponseMetadata carries envelope metadata extracted from a DoodStream response.
type ResponseMetadata struct {
	Status     int
	Msg        string
	ServerTime string
}

// AccountInfo represents normalized output from GET /account/info.
type AccountInfo struct {
	Email              string
	Balance            string
	StorageUsed        int64
	StorageLeft        *int64
	IsStorageUnlimited bool
	PremiumExpire      *string
}

// AccountStat represents a single daily entry from GET /account/stats.
type AccountStat struct {
	ProfitViews string
	Downloads   int64
	Views       int64
	Day         string
	ProfitTotal string
}

// AccountStatsOptions configures optional filters for GET /account/stats.
type AccountStatsOptions struct {
	Last     *int
	FromDate string
	ToDate   string
}

// DmcaItem represents a single entry from GET /dmca/list.
type DmcaItem struct {
	ReportedOn        string
	ProtectedDownload string
	ProtectedEmbed    string
	FileCode          string
	FolderID          string
	DisabledOn        string
}

// DmcaListOptions configures optional pagination for GET /dmca/list.
type DmcaListOptions struct {
	PerPage *int
	Page    *int
}

// UploadServer represents the dynamic upload endpoint returned by GET /upload/server.
type UploadServer struct {
	URL string
}

// UploadedFile represents a file entry returned by POST {uploadServerUrl}.
type UploadedFile struct {
	DownloadURL       string
	SingleImg         string
	Status            int
	FileCode          string
	SplashImg         string
	CanPlay           bool
	Size              int64
	Length            int64
	Uploaded          string
	ProtectedEmbed    string
	ProtectedDownload string
	Title             string
}

// ClonedFile represents the normalized result of GET /file/clone.
type ClonedFile struct {
	EmbedURL          string
	DownloadURL       string
	ProtectedDownload string
	ProtectedEmbed    string
	FileCode          string
}

// RemoteUploadAdded represents the normalized result of GET /upload/url.
type RemoteUploadAdded struct {
	FileCode   string
	NewTitle   string
	TotalSlots int64
	UsedSlots  int64
}

// AddRemoteUploadOptions configures optional parameters for GET /upload/url.
type AddRemoteUploadOptions struct {
	FolderID string
	NewTitle string
}

// RemoteUploadItem represents a transfer from GET /urlupload/list or /urlupload/status.
type RemoteUploadItem struct {
	BytesTotal      int64
	Created         string
	RemoteURL       string
	Status          string
	FileCode        string
	BytesDownloaded int64
	FolderID        string
}

// RemoteUploadSlots represents slot usage returned by GET /urlupload/slots.
type RemoteUploadSlots struct {
	TotalSlots int64
	UsedSlots  int64
}

// RemoteUploadActionOptions configures GET /urlupload/actions flags.
type RemoteUploadActionOptions struct {
	RestartErrors bool
	ClearErrors   bool
	ClearAll      bool
	DeleteCode    string
}

// RemoteUploadActionResult carries envelope metadata returned by GET /urlupload/actions.
type RemoteUploadActionResult struct {
	Msg        string
	Status     int
	ServerTime string
}

// CreatedFolder represents the normalized result of GET /folder/create.
type CreatedFolder struct {
	FolderID string
}

// FolderItem represents a folder entry in GET /folder/list.
type FolderItem struct {
	Name     string
	Code     string
	FolderID string
}

// FolderListOptions configures GET /folder/list.
type FolderListOptions struct {
	FolderID    string
	OnlyFolders bool
}

// FileListItem is the shared normalized file listing model used by folder/list, file/list, and search/videos.
type FileListItem struct {
	DownloadURL string
	SingleImg   string
	FileCode    string
	CanPlay     bool
	Length      int64
	Views       int64
	Uploaded    string
	IsPublic    bool
	FolderID    string
	Title       string
}

// FolderContents represents normalized output from GET /folder/list.
type FolderContents struct {
	Folders []FolderItem
	Files   []FileListItem
}

// FileListOptions configures optional filters for GET /file/list.
// Set at most one of CreatedTimestamp ("YYYY-MM-DD HH:MM:SS") or CreatedMinutesAgo (>= 0).
type FileListOptions struct {
	Page              *int
	PerPage           *int
	FolderID          string
	CreatedTimestamp  string
	CreatedMinutesAgo *int
}

// FileListPage represents normalized pagination output from GET /file/list.
type FileListPage struct {
	TotalPages   int64
	ResultsTotal int64
	Results      int64
	Files        []FileListItem
}

// FileStatusItem represents a status entry from GET /file/check.
type FileStatusItem struct {
	Status   string
	FileCode string
}

// FileInfoItem represents a detailed metadata entry from GET /file/info.
type FileInfoItem struct {
	SingleImg         string
	Status            int
	FileCode          string
	SplashImg         string
	CanPlay           bool
	Size              int64
	Views             int64
	Length            int64
	Uploaded          string
	LastView          *string
	ProtectedEmbed    string
	ProtectedDownload string
	Title             string
}

// FileImageItem represents thumbnail/splash URLs from GET /file/image.
type FileImageItem struct {
	Status    int
	FileCode  string
	Title     string
	SingleImg string
	ThumbImg  string
	SplashImg string
}

// SubtitleTrack describes a remote subtitle track for embed URL builders.
type SubtitleTrack struct {
	FileURL string
	Label   string
}

// EmbedURLOptions configures the composable Extras embed URL builder.
// Subtitles and SubtitleJSONURL are mutually exclusive.
type EmbedURLOptions struct {
	PosterURL       string
	Subtitles       []SubtitleTrack
	SubtitleJSONURL string
}
