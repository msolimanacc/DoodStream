package application

import (
	"context"
	"strconv"
	"strings"

	"github.com/msolimanacc/DoodStream/sdks/go/domain"
	"github.com/msolimanacc/DoodStream/sdks/go/infrastructure"
)

// FileService covers file listing, status checks, info, images, rename, move, and search.
type FileService struct {
	transport domain.HTTPTransport
	apiKey    string
}

// NewFileService creates a FileService.
func NewFileService(transport domain.HTTPTransport, apiKey string) *FileService {
	return &FileService{transport: transport, apiKey: apiKey}
}

// List calls GET /file/list.
func (s *FileService) List(ctx context.Context, opts *domain.FileListOptions) (*domain.FileListPage, error) {
	query := map[string]string{}
	if opts != nil {
		if opts.Page != nil {
			if err := requirePositiveInt(*opts.Page, "page"); err != nil {
				return nil, err
			}
			query["page"] = strconv.Itoa(*opts.Page)
		}
		if opts.PerPage != nil {
			if err := requireRangeInt(*opts.PerPage, 1, 200, "per_page"); err != nil {
				return nil, err
			}
			query["per_page"] = strconv.Itoa(*opts.PerPage)
		}
		if trimmed := strings.TrimSpace(opts.FolderID); trimmed != "" {
			query["fld_id"] = trimmed
		}
		if opts.CreatedTimestamp != "" && opts.CreatedMinutesAgo != nil {
			return nil, &domain.ValidationError{Param: "created", Message: "specify either CreatedTimestamp or CreatedMinutesAgo, not both"}
		}
		if opts.CreatedTimestamp != "" {
			ts, err := validateCreatedTimestamp(opts.CreatedTimestamp)
			if err != nil {
				return nil, err
			}
			query["created"] = ts
		}
		if opts.CreatedMinutesAgo != nil {
			if *opts.CreatedMinutesAgo < 0 {
				return nil, &domain.ValidationError{Param: "created", Message: "created minutes-ago value must be a non-negative integer"}
			}
			query["created"] = strconv.Itoa(*opts.CreatedMinutesAgo)
		}
	}
	resp, err := s.transport.Get(ctx, "/file/list", query, true)
	if err != nil {
		return nil, err
	}
	return infrastructure.ParseFileListPage(resp, s.apiKey)
}

// CheckStatus calls GET /file/check (not legacy file/status).
func (s *FileService) CheckStatus(ctx context.Context, fileCodes ...string) ([]domain.FileStatusItem, error) {
	joined, err := validateFileCodes(fileCodes)
	if err != nil {
		return nil, err
	}
	resp, err := s.transport.Get(ctx, "/file/check", map[string]string{"file_code": joined}, true)
	if err != nil {
		return nil, err
	}
	return infrastructure.ParseFileStatusList(resp, s.apiKey)
}

// GetInfo calls GET /file/info.
func (s *FileService) GetInfo(ctx context.Context, fileCodes ...string) ([]domain.FileInfoItem, error) {
	joined, err := validateFileCodes(fileCodes)
	if err != nil {
		return nil, err
	}
	resp, err := s.transport.Get(ctx, "/file/info", map[string]string{"file_code": joined}, true)
	if err != nil {
		return nil, err
	}
	return infrastructure.ParseFileInfoList(resp, s.apiKey)
}

// GetImages calls GET /file/image.
func (s *FileService) GetImages(ctx context.Context, fileCodes ...string) ([]domain.FileImageItem, error) {
	joined, err := validateFileCodes(fileCodes)
	if err != nil {
		return nil, err
	}
	resp, err := s.transport.Get(ctx, "/file/image", map[string]string{"file_code": joined}, true)
	if err != nil {
		return nil, err
	}
	return infrastructure.ParseFileImageList(resp, s.apiKey)
}

// Rename calls GET /file/rename (mutating GET — never retried on 5xx).
func (s *FileService) Rename(ctx context.Context, fileCode, title string) (bool, error) {
	cleanCode, err := requireNonEmpty(fileCode, "file_code")
	if err != nil {
		return false, err
	}
	cleanTitle, err := requireNonEmpty(title, "title")
	if err != nil {
		return false, err
	}
	resp, err := s.transport.Get(ctx, "/file/rename", map[string]string{
		"file_code": cleanCode,
		"title":     cleanTitle,
	}, false)
	if err != nil {
		return false, err
	}
	return infrastructure.ParseBoolResult(resp, s.apiKey)
}

// Move calls GET /file/move (mutating GET — never retried on 5xx).
func (s *FileService) Move(ctx context.Context, fileCode, folderID string) (bool, error) {
	cleanCode, err := requireNonEmpty(fileCode, "file_code")
	if err != nil {
		return false, err
	}
	cleanFolder, err := requireNonEmpty(folderID, "fld_id")
	if err != nil {
		return false, err
	}
	resp, err := s.transport.Get(ctx, "/file/move", map[string]string{
		"file_code": cleanCode,
		"fld_id":    cleanFolder,
	}, false)
	if err != nil {
		return false, err
	}
	return infrastructure.ParseBoolResult(resp, s.apiKey)
}

// Search calls GET /search/videos.
func (s *FileService) Search(ctx context.Context, searchTerm string) ([]domain.FileListItem, error) {
	cleanTerm, err := requireNonEmpty(searchTerm, "search_term")
	if err != nil {
		return nil, err
	}
	resp, err := s.transport.Get(ctx, "/search/videos", map[string]string{"search_term": cleanTerm}, true)
	if err != nil {
		return nil, err
	}
	return infrastructure.ParseSearchVideos(resp, s.apiKey)
}
