package doodstream

import (
	"net/http"
	"net/url"
	"strings"

	"github.com/msolimanacc/DoodStream/sdks/go/application"
	"github.com/msolimanacc/DoodStream/sdks/go/domain"
	"github.com/msolimanacc/DoodStream/sdks/go/infrastructure"
)

// Re-exported defaults.
const (
	DefaultBaseURL       = domain.DefaultBaseURL
	DefaultEmbedBaseURL  = domain.DefaultEmbedBaseURL
	DefaultTimeout       = domain.DefaultTimeout
	DefaultUploadTimeout = domain.DefaultUploadTimeout
	DefaultMaxRetries    = domain.DefaultMaxRetries
	DefaultBaseDelay     = domain.DefaultBaseDelay
	DefaultMaxDelay      = domain.DefaultMaxDelay
	DefaultJitterFactor  = domain.DefaultJitterFactor
	DefaultUserAgent     = domain.DefaultUserAgent
)

// Re-exported configuration and port types.
type (
	Config      = domain.Config
	RetryPolicy = domain.RetryPolicy
	Sleeper     = domain.Sleeper
	RateLimiter = domain.RateLimiter
)

// DefaultRetryPolicy returns the default idempotency-safe retry policy.
func DefaultRetryPolicy() RetryPolicy {
	return domain.DefaultRetryPolicy()
}

// Re-exported typed error types supporting errors.As.
type (
	DoodStreamError     = domain.DoodStreamError
	ValidationError     = domain.ValidationError
	AuthenticationError = domain.AuthenticationError
	RateLimitError      = domain.RateLimitError
	NotFoundError       = domain.NotFoundError
	APIError            = domain.APIError
	NetworkError        = domain.NetworkError
)

// Re-exported domain model and option types.
type (
	ResponseMetadata          = domain.ResponseMetadata
	AccountInfo               = domain.AccountInfo
	AccountStat               = domain.AccountStat
	AccountStatsOptions       = domain.AccountStatsOptions
	DmcaItem                  = domain.DmcaItem
	DmcaListOptions           = domain.DmcaListOptions
	UploadServer              = domain.UploadServer
	UploadedFile              = domain.UploadedFile
	ClonedFile                = domain.ClonedFile
	RemoteUploadAdded         = domain.RemoteUploadAdded
	AddRemoteUploadOptions    = domain.AddRemoteUploadOptions
	RemoteUploadItem          = domain.RemoteUploadItem
	RemoteUploadSlots         = domain.RemoteUploadSlots
	RemoteUploadActionOptions = domain.RemoteUploadActionOptions
	RemoteUploadActionResult  = domain.RemoteUploadActionResult
	CreatedFolder             = domain.CreatedFolder
	FolderItem                = domain.FolderItem
	FolderListOptions         = domain.FolderListOptions
	FileListItem              = domain.FileListItem
	FolderContents            = domain.FolderContents
	FileListOptions           = domain.FileListOptions
	FileListPage              = domain.FileListPage
	FileStatusItem            = domain.FileStatusItem
	FileInfoItem              = domain.FileInfoItem
	FileImageItem             = domain.FileImageItem
	SubtitleTrack             = domain.SubtitleTrack
	EmbedURLOptions           = domain.EmbedURLOptions
)

// Client is the composition root for the DoodStream Go SDK.
// It is safe for concurrent use by multiple goroutines.
type Client struct {
	config      domain.Config
	ownedClient *http.Client

	Account      *application.AccountService
	Upload       *application.UploadService
	RemoteUpload *application.RemoteUploadService
	Folders      *application.FolderService
	Files        *application.FileService
	Extras       *application.ExtrasService
}

// NewClient constructs a configured DoodStream Client with zero external dependencies.
func NewClient(apiKey string, opts ...Option) (*Client, error) {
	trimmedKey := strings.TrimSpace(apiKey)
	if trimmedKey == "" {
		return nil, &domain.ValidationError{Param: "apiKey", Message: "apiKey must not be empty"}
	}

	options := clientOptions{
		config: domain.Config{
			APIKey:        trimmedKey,
			BaseURL:       domain.DefaultBaseURL,
			EmbedBaseURL:  domain.DefaultEmbedBaseURL,
			Timeout:       domain.DefaultTimeout,
			UploadTimeout: domain.DefaultUploadTimeout,
			RetryPolicy:   domain.DefaultRetryPolicy(),
			UserAgent:     domain.DefaultUserAgent,
		},
	}
	for _, opt := range opts {
		if opt != nil {
			opt(&options)
		}
	}

	options.config.BaseURL = strings.TrimRight(strings.TrimSpace(options.config.BaseURL), "/")
	if err := validateBaseURL(options.config.BaseURL, "baseURL"); err != nil {
		return nil, err
	}

	options.config.EmbedBaseURL = strings.TrimRight(strings.TrimSpace(options.config.EmbedBaseURL), "/")
	if err := validateBaseURL(options.config.EmbedBaseURL, "embedBaseURL"); err != nil {
		return nil, err
	}

	if options.config.Timeout < 0 {
		return nil, &domain.ValidationError{Param: "timeout", Message: "timeout must be non-negative"}
	}
	if options.config.UploadTimeout < 0 {
		return nil, &domain.ValidationError{Param: "uploadTimeout", Message: "uploadTimeout must be non-negative"}
	}
	if !options.retryPolicySet {
		options.config.RetryPolicy = domain.DefaultRetryPolicy()
	}

	var ownedClient *http.Client
	httpClient := options.httpClient
	if httpClient == nil {
		ownedClient = &http.Client{}
		httpClient = ownedClient
	}

	rawTransport := infrastructure.NewHTTPAdapter(options.config, httpClient, options.rateLimiter)
	transport := infrastructure.NewRetryTransport(
		rawTransport,
		options.config.RetryPolicy,
		options.config.APIKey,
		options.sleeper,
		options.randFn,
	)

	return &Client{
		config:       options.config,
		ownedClient:  ownedClient,
		Account:      application.NewAccountService(transport, options.config.APIKey),
		Upload:       application.NewUploadService(transport, options.config.APIKey),
		RemoteUpload: application.NewRemoteUploadService(transport, options.config.APIKey),
		Folders:      application.NewFolderService(transport, options.config.APIKey),
		Files:        application.NewFileService(transport, options.config.APIKey),
		Extras:       application.NewExtrasService(options.config.EmbedBaseURL),
	}, nil
}

// Config returns a copy of the client configuration.
// Calling Config().String() or fmt.Sprintf("%#v", client.Config()) redacts the API key.
func (c *Client) Config() Config {
	return c.config
}

// Close releases idle HTTP connections if the client created its own internal *http.Client.
// Custom clients supplied via WithHTTPClient are left untouched.
func (c *Client) Close() {
	if c.ownedClient != nil {
		c.ownedClient.CloseIdleConnections()
	}
}

func validateBaseURL(raw, param string) error {
	if raw == "" {
		return &domain.ValidationError{Param: param, Message: param + " must not be empty"}
	}
	u, err := url.Parse(raw)
	if err != nil || (u.Scheme != "http" && u.Scheme != "https") || u.Host == "" {
		return &domain.ValidationError{Param: param, Message: param + " must be an absolute http or https URL"}
	}
	return nil
}
