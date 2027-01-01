package application

import (
	"context"
	"strings"

	"github.com/msolimanacc/DoodStream/sdks/go/domain"
	"github.com/msolimanacc/DoodStream/sdks/go/infrastructure"
)

// RemoteUploadService covers URL remote upload endpoints.
type RemoteUploadService struct {
	transport domain.HTTPTransport
	apiKey    string
}

// NewRemoteUploadService creates a RemoteUploadService.
func NewRemoteUploadService(transport domain.HTTPTransport, apiKey string) *RemoteUploadService {
	return &RemoteUploadService{transport: transport, apiKey: apiKey}
}

// Add calls GET /upload/url (mutating GET — never retried on 5xx).
func (s *RemoteUploadService) Add(ctx context.Context, remoteURL string, opts *domain.AddRemoteUploadOptions) (*domain.RemoteUploadAdded, error) {
	cleanURL, err := validateHTTPURL(remoteURL, "url")
	if err != nil {
		return nil, err
	}
	query := map[string]string{
		"url": cleanURL,
	}
	if opts != nil {
		if trimmed := strings.TrimSpace(opts.FolderID); trimmed != "" {
			query["fld_id"] = trimmed
		}
		if trimmed := strings.TrimSpace(opts.NewTitle); trimmed != "" {
			query["new_title"] = trimmed
		}
	}
	resp, err := s.transport.Get(ctx, "/upload/url", query, false)
	if err != nil {
		return nil, err
	}
	return infrastructure.ParseRemoteUploadAdded(resp, s.apiKey)
}

// List calls GET /urlupload/list.
func (s *RemoteUploadService) List(ctx context.Context) ([]domain.RemoteUploadItem, error) {
	resp, err := s.transport.Get(ctx, "/urlupload/list", nil, true)
	if err != nil {
		return nil, err
	}
	return infrastructure.ParseRemoteUploadItems(resp, s.apiKey)
}

// GetStatus calls GET /urlupload/status.
func (s *RemoteUploadService) GetStatus(ctx context.Context, fileCode string) ([]domain.RemoteUploadItem, error) {
	cleanCode, err := requireNonEmpty(fileCode, "file_code")
	if err != nil {
		return nil, err
	}
	resp, err := s.transport.Get(ctx, "/urlupload/status", map[string]string{"file_code": cleanCode}, true)
	if err != nil {
		return nil, err
	}
	return infrastructure.ParseRemoteUploadItems(resp, s.apiKey)
}

// GetSlots calls GET /urlupload/slots.
func (s *RemoteUploadService) GetSlots(ctx context.Context) (*domain.RemoteUploadSlots, error) {
	resp, err := s.transport.Get(ctx, "/urlupload/slots", nil, true)
	if err != nil {
		return nil, err
	}
	return infrastructure.ParseRemoteUploadSlots(resp, s.apiKey)
}

// PerformActions calls GET /urlupload/actions (mutating GET — never retried on 5xx).
func (s *RemoteUploadService) PerformActions(ctx context.Context, opts domain.RemoteUploadActionOptions) (*domain.RemoteUploadActionResult, error) {
	query := map[string]string{}
	if opts.RestartErrors {
		query["restart_errors"] = "1"
	}
	if opts.ClearErrors {
		query["clear_errors"] = "1"
	}
	if opts.ClearAll {
		query["clear_all"] = "1"
	}
	if trimmed := strings.TrimSpace(opts.DeleteCode); trimmed != "" {
		query["delete_code"] = trimmed
	}
	if len(query) == 0 {
		return nil, &domain.ValidationError{Param: "actions", Message: "at least one remote upload action must be specified"}
	}
	resp, err := s.transport.Get(ctx, "/urlupload/actions", query, false)
	if err != nil {
		return nil, err
	}
	return infrastructure.ParseRemoteUploadActionResult(resp, s.apiKey)
}

// RestartErrors restarts all errored remote uploads.
func (s *RemoteUploadService) RestartErrors(ctx context.Context) (*domain.RemoteUploadActionResult, error) {
	return s.PerformActions(ctx, domain.RemoteUploadActionOptions{RestartErrors: true})
}

// ClearErrors clears all errored remote uploads.
func (s *RemoteUploadService) ClearErrors(ctx context.Context) (*domain.RemoteUploadActionResult, error) {
	return s.PerformActions(ctx, domain.RemoteUploadActionOptions{ClearErrors: true})
}

// ClearAll clears all remote uploads.
func (s *RemoteUploadService) ClearAll(ctx context.Context) (*domain.RemoteUploadActionResult, error) {
	return s.PerformActions(ctx, domain.RemoteUploadActionOptions{ClearAll: true})
}

// DeleteTransfer deletes a specific remote upload by file code.
func (s *RemoteUploadService) DeleteTransfer(ctx context.Context, fileCode string) (*domain.RemoteUploadActionResult, error) {
	cleanCode, err := requireNonEmpty(fileCode, "file_code")
	if err != nil {
		return nil, err
	}
	return s.PerformActions(ctx, domain.RemoteUploadActionOptions{DeleteCode: cleanCode})
}
