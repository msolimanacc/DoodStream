package application

import (
	"context"
	"io"
	"os"
	"path/filepath"
	"strings"

	"github.com/msolimanacc/DoodStream/sdks/go/domain"
	"github.com/msolimanacc/DoodStream/sdks/go/infrastructure"
)

// UploadService covers local streaming uploads, upload server discovery, and file cloning.
type UploadService struct {
	transport domain.HTTPTransport
	apiKey    string
}

// NewUploadService creates an UploadService.
func NewUploadService(transport domain.HTTPTransport, apiKey string) *UploadService {
	return &UploadService{transport: transport, apiKey: apiKey}
}

// GetUploadServer calls GET /upload/server (idempotent read).
func (s *UploadService) GetUploadServer(ctx context.Context) (*domain.UploadServer, error) {
	resp, err := s.transport.Get(ctx, "/upload/server", nil, true)
	if err != nil {
		return nil, err
	}
	return infrastructure.ParseUploadServer(resp, s.apiKey)
}

func (s *UploadService) buildFields(folderID string) map[string]string {
	fields := map[string]string{
		"api_key": s.apiKey,
	}
	if trimmed := strings.TrimSpace(folderID); trimmed != "" {
		fields["fld_id"] = trimmed
	}
	return fields
}

// UploadToServer streams a non-replayable io.Reader to uploadServerURL.
// Non-seekable readers are never buffered and never retried on 429 or 5xx.
func (s *UploadService) UploadToServer(ctx context.Context, uploadServerURL, filename string, r io.Reader, folderID string) ([]domain.UploadedFile, error) {
	cleanURL, err := validateHTTPURL(uploadServerURL, "uploadServerURL")
	if err != nil {
		return nil, err
	}
	cleanName, err := requireNonEmpty(filename, "filename")
	if err != nil {
		return nil, err
	}
	if r == nil {
		return nil, &domain.ValidationError{Param: "reader", Message: "reader must not be nil"}
	}
	resp, err := s.transport.PostMultipart(ctx, cleanURL, s.buildFields(folderID), domain.MultipartFilePart{
		FieldName:  "file",
		FileName:   cleanName,
		Reader:     r,
		Replayable: false,
	})
	if err != nil {
		return nil, err
	}
	return infrastructure.ParseUploadedFiles(resp, s.apiKey)
}

// UploadToServerReplayable streams from factory to uploadServerURL.
// Because factory yields a fresh io.ReadCloser per attempt, HTTP/API 429 retries reuse uploadServerURL.
func (s *UploadService) UploadToServerReplayable(ctx context.Context, uploadServerURL, filename string, factory func() (io.ReadCloser, error), folderID string) ([]domain.UploadedFile, error) {
	cleanURL, err := validateHTTPURL(uploadServerURL, "uploadServerURL")
	if err != nil {
		return nil, err
	}
	cleanName, err := requireNonEmpty(filename, "filename")
	if err != nil {
		return nil, err
	}
	if factory == nil {
		return nil, &domain.ValidationError{Param: "factory", Message: "stream factory must not be nil"}
	}
	resp, err := s.transport.PostMultipart(ctx, cleanURL, s.buildFields(folderID), domain.MultipartFilePart{
		FieldName:  "file",
		FileName:   cleanName,
		Open:       factory,
		Replayable: true,
	})
	if err != nil {
		return nil, err
	}
	return infrastructure.ParseUploadedFiles(resp, s.apiKey)
}

// UploadFile fetches an upload server URL and streams a non-replayable io.Reader (no 429 retry on POST).
func (s *UploadService) UploadFile(ctx context.Context, filename string, r io.Reader, folderID string) ([]domain.UploadedFile, error) {
	cleanName, err := requireNonEmpty(filename, "filename")
	if err != nil {
		return nil, err
	}
	if r == nil {
		return nil, &domain.ValidationError{Param: "reader", Message: "reader must not be nil"}
	}
	srv, err := s.GetUploadServer(ctx)
	if err != nil {
		return nil, err
	}
	return s.UploadToServer(ctx, srv.URL, cleanName, r, folderID)
}

// UploadFileReplayable fetches an upload server URL once and streams from factory,
// retrying POST on 429 while reusing the same uploadServerUrl.
func (s *UploadService) UploadFileReplayable(ctx context.Context, filename string, factory func() (io.ReadCloser, error), folderID string) ([]domain.UploadedFile, error) {
	cleanName, err := requireNonEmpty(filename, "filename")
	if err != nil {
		return nil, err
	}
	if factory == nil {
		return nil, &domain.ValidationError{Param: "factory", Message: "stream factory must not be nil"}
	}
	srv, err := s.GetUploadServer(ctx)
	if err != nil {
		return nil, err
	}
	return s.UploadToServerReplayable(ctx, srv.URL, cleanName, factory, folderID)
}

// UploadFileFromPath streams a local file from disk without buffering it in RAM.
// Replayable on 429 because each attempt re-opens the file path lazily.
func (s *UploadService) UploadFileFromPath(ctx context.Context, filePath, folderID string) ([]domain.UploadedFile, error) {
	cleanPath, err := requireNonEmpty(filePath, "filePath")
	if err != nil {
		return nil, err
	}
	info, err := os.Stat(cleanPath)
	if err != nil {
		return nil, &domain.ValidationError{Param: "filePath", Message: "file does not exist or cannot be accessed"}
	}
	if info.IsDir() {
		return nil, &domain.ValidationError{Param: "filePath", Message: "filePath must point to a file, not a directory"}
	}
	filename := filepath.Base(cleanPath)
	return s.UploadFileReplayable(ctx, filename, func() (io.ReadCloser, error) {
		return os.Open(cleanPath)
	}, folderID)
}

// CloneFile calls GET /file/clone (mutating GET — never retried on 5xx).
func (s *UploadService) CloneFile(ctx context.Context, fileCode, folderID string) (*domain.ClonedFile, error) {
	cleanCode, err := requireNonEmpty(fileCode, "file_code")
	if err != nil {
		return nil, err
	}
	query := map[string]string{
		"file_code": cleanCode,
	}
	if trimmed := strings.TrimSpace(folderID); trimmed != "" {
		query["fld_id"] = trimmed
	}
	resp, err := s.transport.Get(ctx, "/file/clone", query, false)
	if err != nil {
		return nil, err
	}
	return infrastructure.ParseClonedFile(resp, s.apiKey)
}
