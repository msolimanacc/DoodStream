package application

import (
	"fmt"
	"net/url"
	"strings"
	"unicode"

	"github.com/msolimanacc/DoodStream/sdks/go/domain"
)

// ExtrasService provides pure, zero-network embed URL builders.
type ExtrasService struct {
	embedBaseURL string
}

// NewExtrasService creates an ExtrasService targeting embedBaseURL (trailing slash stripped).
func NewExtrasService(embedBaseURL string) *ExtrasService {
	base := strings.TrimRight(strings.TrimSpace(embedBaseURL), "/")
	if base == "" {
		base = domain.DefaultEmbedBaseURL
	}
	return &ExtrasService{embedBaseURL: base}
}

// ExtractFileCode extracts and validates a bare file code from a bare code,
// relative /e/{code} path, protocol-relative //host/e/{code}, or full mirror URL.
// Rejects extra path segments and internal whitespace.
func (s *ExtrasService) ExtractFileCode(fileCodeOrEmbedPath string) (string, error) {
	normalized := strings.TrimSpace(fileCodeOrEmbedPath)
	if normalized == "" {
		return "", &domain.ValidationError{Param: "fileCodeOrEmbedPath", Message: "file code or embed path must not be empty"}
	}

	lower := strings.ToLower(normalized)
	switch {
	case strings.HasPrefix(lower, "http://"), strings.HasPrefix(lower, "https://"), strings.HasPrefix(normalized, "//"):
		toParse := normalized
		if strings.HasPrefix(normalized, "//") {
			toParse = "https:" + normalized
		}
		u, err := url.Parse(toParse)
		if err != nil || u.Host == "" {
			return "", &domain.ValidationError{Param: "fileCodeOrEmbedPath", Message: "invalid embed URL"}
		}
		p := u.Path
		if !strings.HasPrefix(p, "/e/") {
			return "", &domain.ValidationError{Param: "fileCodeOrEmbedPath", Message: "embed URL path must start with /e/"}
		}
		normalized = strings.TrimPrefix(p, "/e/")
	case strings.HasPrefix(normalized, "/e/"):
		normalized = strings.TrimPrefix(normalized, "/e/")
	case strings.HasPrefix(normalized, "/"):
		return "", &domain.ValidationError{Param: "fileCodeOrEmbedPath", Message: "relative embed path must start with /e/"}
	}

	if normalized == "" || strings.Contains(normalized, "/") || strings.ContainsAny(normalized, "?#") {
		return "", &domain.ValidationError{Param: "fileCodeOrEmbedPath", Message: "could not extract a valid file code without extra path segments"}
	}
	for _, r := range normalized {
		if unicode.IsSpace(r) {
			return "", &domain.ValidationError{Param: "fileCodeOrEmbedPath", Message: "file code must not contain whitespace"}
		}
	}
	return normalized, nil
}

// BuildRemoteSplashURL builds {embedBaseURL}/e/{code}?c_poster={encoded}.
func (s *ExtrasService) BuildRemoteSplashURL(fileCodeOrEmbedPath, posterURL string) (string, error) {
	code, err := s.ExtractFileCode(fileCodeOrEmbedPath)
	if err != nil {
		return "", err
	}
	cleanPoster, err := validateHTTPURL(posterURL, "posterURL")
	if err != nil {
		return "", err
	}
	return s.embedBaseURL + "/e/" + code + "?c_poster=" + url.QueryEscape(cleanPoster), nil
}

// BuildRemoteSubtitlesURL builds {embedBaseURL}/e/{code}?c1_file=...&c1_label=...
func (s *ExtrasService) BuildRemoteSubtitlesURL(fileCodeOrEmbedPath string, subtitles []domain.SubtitleTrack) (string, error) {
	code, err := s.ExtractFileCode(fileCodeOrEmbedPath)
	if err != nil {
		return "", err
	}
	if len(subtitles) == 0 {
		return "", &domain.ValidationError{Param: "subtitles", Message: "at least one subtitle track is required"}
	}
	params, err := buildSubtitleParams(subtitles)
	if err != nil {
		return "", err
	}
	return s.embedBaseURL + "/e/" + code + "?" + strings.Join(params, "&"), nil
}

// BuildRemoteSubtitleJSONURL builds {embedBaseURL}/e/{code}?subtitle_json={encoded}.
func (s *ExtrasService) BuildRemoteSubtitleJSONURL(fileCodeOrEmbedPath, subtitleJSONURL string) (string, error) {
	code, err := s.ExtractFileCode(fileCodeOrEmbedPath)
	if err != nil {
		return "", err
	}
	cleanJSON, err := validateHTTPURL(subtitleJSONURL, "subtitleJSONURL")
	if err != nil {
		return "", err
	}
	return s.embedBaseURL + "/e/" + code + "?subtitle_json=" + url.QueryEscape(cleanJSON), nil
}

// BuildEmbedURL composes an embed URL with optional poster and either Subtitles OR SubtitleJSONURL.
func (s *ExtrasService) BuildEmbedURL(fileCodeOrEmbedPath string, opts domain.EmbedURLOptions) (string, error) {
	code, err := s.ExtractFileCode(fileCodeOrEmbedPath)
	if err != nil {
		return "", err
	}
	hasSubs := len(opts.Subtitles) > 0
	hasJSON := strings.TrimSpace(opts.SubtitleJSONURL) != ""
	if hasSubs && hasJSON {
		return "", &domain.ValidationError{Param: "options", Message: "Subtitles and SubtitleJSONURL cannot both be specified"}
	}

	var params []string
	if strings.TrimSpace(opts.PosterURL) != "" {
		cleanPoster, err := validateHTTPURL(opts.PosterURL, "PosterURL")
		if err != nil {
			return "", err
		}
		params = append(params, "c_poster="+url.QueryEscape(cleanPoster))
	}
	if hasSubs {
		subParams, err := buildSubtitleParams(opts.Subtitles)
		if err != nil {
			return "", err
		}
		params = append(params, subParams...)
	}
	if hasJSON {
		cleanJSON, err := validateHTTPURL(opts.SubtitleJSONURL, "SubtitleJSONURL")
		if err != nil {
			return "", err
		}
		params = append(params, "subtitle_json="+url.QueryEscape(cleanJSON))
	}

	base := s.embedBaseURL + "/e/" + code
	if len(params) == 0 {
		return base, nil
	}
	return base + "?" + strings.Join(params, "&"), nil
}

func buildSubtitleParams(subtitles []domain.SubtitleTrack) ([]string, error) {
	params := make([]string, 0, len(subtitles)*2)
	for i, track := range subtitles {
		idx := i + 1
		cleanURL, err := validateHTTPURL(track.FileURL, fmt.Sprintf("subtitles[%d].FileURL", i))
		if err != nil {
			return nil, err
		}
		cleanLabel, err := requireNonEmpty(track.Label, fmt.Sprintf("subtitles[%d].Label", i))
		if err != nil {
			return nil, err
		}
		params = append(params,
			fmt.Sprintf("c%d_file=%s", idx, url.QueryEscape(cleanURL)),
			fmt.Sprintf("c%d_label=%s", idx, url.QueryEscape(cleanLabel)),
		)
	}
	return params, nil
}
