package application

import (
	"context"
	"strings"

	"github.com/msolimanacc/DoodStream/sdks/go/domain"
	"github.com/msolimanacc/DoodStream/sdks/go/infrastructure"
)

// FolderService covers folder creation, renaming, and listing.
type FolderService struct {
	transport domain.HTTPTransport
	apiKey    string
}

// NewFolderService creates a FolderService.
func NewFolderService(transport domain.HTTPTransport, apiKey string) *FolderService {
	return &FolderService{transport: transport, apiKey: apiKey}
}

// Create calls GET /folder/create (mutating GET — never retried on 5xx).
func (s *FolderService) Create(ctx context.Context, name, parentID string) (*domain.CreatedFolder, error) {
	cleanName, err := requireNonEmpty(name, "name")
	if err != nil {
		return nil, err
	}
	query := map[string]string{
		"name": cleanName,
	}
	if trimmed := strings.TrimSpace(parentID); trimmed != "" {
		query["parent_id"] = trimmed
	}
	resp, err := s.transport.Get(ctx, "/folder/create", query, false)
	if err != nil {
		return nil, err
	}
	return infrastructure.ParseCreatedFolder(resp, s.apiKey)
}

// Rename calls GET /folder/rename (mutating GET — never retried on 5xx).
func (s *FolderService) Rename(ctx context.Context, folderID, name string) (bool, error) {
	cleanID, err := requireNonEmpty(folderID, "fld_id")
	if err != nil {
		return false, err
	}
	cleanName, err := requireNonEmpty(name, "name")
	if err != nil {
		return false, err
	}
	resp, err := s.transport.Get(ctx, "/folder/rename", map[string]string{
		"fld_id": cleanID,
		"name":   cleanName,
	}, false)
	if err != nil {
		return false, err
	}
	return infrastructure.ParseBoolResult(resp, s.apiKey)
}

// List calls GET /folder/list (defaults fld_id to "0" for root).
func (s *FolderService) List(ctx context.Context, opts *domain.FolderListOptions) (*domain.FolderContents, error) {
	folderID := "0"
	query := map[string]string{}
	if opts != nil {
		if trimmed := strings.TrimSpace(opts.FolderID); trimmed != "" {
			folderID = trimmed
		}
		if opts.OnlyFolders {
			query["only_folders"] = "1"
		}
	}
	query["fld_id"] = folderID
	resp, err := s.transport.Get(ctx, "/folder/list", query, true)
	if err != nil {
		return nil, err
	}
	return infrastructure.ParseFolderContents(resp, s.apiKey)
}
