package infrastructure

import (
	"bytes"
	"encoding/json"
	"fmt"
	"strconv"
	"strings"

	"github.com/msolimanacc/DoodStream/sdks/go/domain"
)

func isAuthFailureMsg(msg string) bool {
	lower := strings.ToLower(strings.TrimSpace(msg))
	if lower == "" {
		return false
	}
	return strings.Contains(lower, "invalid key") ||
		strings.Contains(lower, "invalid api key") ||
		strings.Contains(lower, "wrong auth") ||
		strings.Contains(lower, "unauthorized") ||
		strings.Contains(lower, "forbidden") ||
		strings.Contains(lower, "missing key")
}

// isAPILevelRateLimit reports whether an HTTP 200 JSON body carries envelope status 429 or "429".
func isAPILevelRateLimit(body []byte) bool {
	var env struct {
		Status json.RawMessage `json:"status"`
	}
	if err := json.Unmarshal(body, &env); err != nil {
		return false
	}
	status, ok := parseStatusCode(env.Status)
	return ok && status == 429
}

func parseStatusCode(raw json.RawMessage) (int, bool) {
	trimmed := bytes.TrimSpace(raw)
	if len(trimmed) == 0 || bytes.Equal(trimmed, []byte("null")) {
		return 0, false
	}
	if trimmed[0] == '"' {
		var s string
		if err := json.Unmarshal(trimmed, &s); err != nil {
			return 0, false
		}
		s = strings.TrimSpace(s)
		if s == "" {
			return 0, false
		}
		v, err := strconv.Atoi(s)
		if err != nil {
			return 0, false
		}
		return v, true
	}
	// Accept JSON integer number only (reject floats with fractional part, bools, objects, arrays).
	var n json.Number
	dec := json.NewDecoder(bytes.NewReader(trimmed))
	dec.UseNumber()
	if err := dec.Decode(&n); err != nil {
		return 0, false
	}
	v, err := strconv.Atoi(n.String())
	if err != nil {
		return 0, false
	}
	return v, true
}

func nonJSONError(resp *domain.HTTPResponse, apiKey string) error {
	snippet := CreateSnippet(resp.Body, apiKey, DefaultSnippetMaxLen)
	msg := fmt.Sprintf("Unexpected non-JSON response (HTTP %d).", resp.StatusCode)
	if snippet != "" {
		msg = fmt.Sprintf("Unexpected non-JSON response (HTTP %d): %s", resp.StatusCode, snippet)
	}
	switch resp.StatusCode {
	case 401, 403:
		return &domain.AuthenticationError{
			Message:     msg,
			Status:      resp.StatusCode,
			BodySnippet: snippet,
		}
	case 404:
		return &domain.NotFoundError{
			Message:     msg,
			Status:      resp.StatusCode,
			BodySnippet: snippet,
		}
	case 429:
		return &domain.RateLimitError{
			Message:     msg,
			Status:      resp.StatusCode,
			BodySnippet: snippet,
			RetryAfter:  resp.RetryAfter,
		}
	default:
		return &domain.APIError{
			Message:     msg,
			Status:      resp.StatusCode,
			BodySnippet: snippet,
		}
	}
}

func mapEnvelopeError(status int, apiMsg, serverTime, snippet, apiKey string, retryAfter *domain.HTTPResponse) error {
	displayMsg := apiMsg
	if displayMsg == "" {
		if snippet != "" {
			displayMsg = snippet
		} else {
			displayMsg = fmt.Sprintf("Request failed with status %d.", status)
		}
	}
	displayMsg = RedactAPIKey(displayMsg, apiKey)
	if status == 401 || status == 403 || isAuthFailureMsg(apiMsg) {
		return &domain.AuthenticationError{
			Message:     displayMsg,
			Status:      status,
			APIMessage:  apiMsg,
			ServerTime:  serverTime,
			BodySnippet: snippet,
		}
	}
	if status == 429 {
		rl := &domain.RateLimitError{
			Message:     displayMsg,
			Status:      status,
			APIMessage:  apiMsg,
			ServerTime:  serverTime,
			BodySnippet: snippet,
		}
		if retryAfter != nil {
			rl.RetryAfter = retryAfter.RetryAfter
		}
		return rl
	}
	if status == 404 {
		return &domain.NotFoundError{
			Message:     displayMsg,
			Status:      status,
			APIMessage:  apiMsg,
			ServerTime:  serverTime,
			BodySnippet: snippet,
		}
	}
	return &domain.APIError{
		Message:     displayMsg,
		Status:      status,
		APIMessage:  apiMsg,
		ServerTime:  serverTime,
		BodySnippet: snippet,
	}
}

// ParseEnvelope validates HTTP status and JSON envelope status (requiring explicit 200 on 2xx).
// Returns the decoded top-level JSON object map and extracted ResponseMetadata.
func ParseEnvelope(resp *domain.HTTPResponse, apiKey string) (map[string]json.RawMessage, domain.ResponseMetadata, error) {
	trimmed := bytes.TrimSpace(resp.Body)
	if len(trimmed) == 0 || trimmed[0] != '{' {
		return nil, domain.ResponseMetadata{}, nonJSONError(resp, apiKey)
	}

	var obj map[string]json.RawMessage
	if err := json.Unmarshal(trimmed, &obj); err != nil {
		return nil, domain.ResponseMetadata{}, nonJSONError(resp, apiKey)
	}

	apiMsg := RedactAPIKey(readString(obj, "msg"), apiKey)
	serverTime := readString(obj, "server_time")
	snippet := CreateSnippet(resp.Body, apiKey, DefaultSnippetMaxLen)

	envStatus, hasStatus := parseStatusCode(obj["status"])
	if !hasStatus {
		effectiveStatus := resp.StatusCode
		if effectiveStatus <= 0 {
			effectiveStatus = 200
		}
		if resp.StatusCode == 401 || resp.StatusCode == 403 || isAuthFailureMsg(apiMsg) {
			msg := apiMsg
			if msg == "" {
				msg = "Authentication failed."
			}
			return nil, domain.ResponseMetadata{}, &domain.AuthenticationError{
				Message:     msg,
				Status:      effectiveStatus,
				APIMessage:  apiMsg,
				ServerTime:  serverTime,
				BodySnippet: snippet,
			}
		}
		if resp.StatusCode == 429 {
			return nil, domain.ResponseMetadata{}, &domain.RateLimitError{
				Message:     firstNonEmpty(apiMsg, snippet, "Too Many Requests"),
				Status:      429,
				APIMessage:  apiMsg,
				ServerTime:  serverTime,
				BodySnippet: snippet,
				RetryAfter:  resp.RetryAfter,
			}
		}
		if resp.StatusCode == 404 {
			return nil, domain.ResponseMetadata{}, &domain.NotFoundError{
				Message:     firstNonEmpty(apiMsg, snippet, "Not Found"),
				Status:      404,
				APIMessage:  apiMsg,
				ServerTime:  serverTime,
				BodySnippet: snippet,
			}
		}
		errMsg := "Response envelope is missing a valid integer status."
		if snippet != "" {
			errMsg = fmt.Sprintf("%s Body: %s", errMsg, snippet)
		}
		return nil, domain.ResponseMetadata{}, &domain.APIError{
			Message:     errMsg,
			Status:      effectiveStatus,
			APIMessage:  apiMsg,
			ServerTime:  serverTime,
			BodySnippet: snippet,
		}
	}

	if resp.StatusCode >= 400 {
		effectiveStatus := resp.StatusCode
		if envStatus != 200 {
			effectiveStatus = envStatus
		}
		return nil, domain.ResponseMetadata{}, mapEnvelopeError(effectiveStatus, apiMsg, serverTime, snippet, apiKey, resp)
	}

	if envStatus != 200 {
		return nil, domain.ResponseMetadata{}, mapEnvelopeError(envStatus, apiMsg, serverTime, snippet, apiKey, resp)
	}

	return obj, domain.ResponseMetadata{
		Status:     envStatus,
		Msg:        apiMsg,
		ServerTime: serverTime,
	}, nil
}

func firstNonEmpty(vals ...string) string {
	for _, v := range vals {
		if v != "" {
			return v
		}
	}
	return ""
}

func isNullOrEmpty(raw json.RawMessage) bool {
	trimmed := bytes.TrimSpace(raw)
	return len(trimmed) == 0 || bytes.Equal(trimmed, []byte("null"))
}

func readString(m map[string]json.RawMessage, keys ...string) string {
	for _, k := range keys {
		raw, ok := m[k]
		if !ok || isNullOrEmpty(raw) {
			continue
		}
		trimmed := bytes.TrimSpace(raw)
		if trimmed[0] == '"' {
			var s string
			if err := json.Unmarshal(trimmed, &s); err == nil {
				return s
			}
			continue
		}
		return string(trimmed)
	}
	return ""
}

// readNullableString returns nil if all candidate keys are missing, null, or empty string "".
// This handles both last_view: "" -> nil and premim_expire: "" falling back to premium_expire.
func readNullableString(m map[string]json.RawMessage, keys ...string) *string {
	for _, k := range keys {
		raw, ok := m[k]
		if !ok || isNullOrEmpty(raw) {
			continue
		}
		trimmed := bytes.TrimSpace(raw)
		if trimmed[0] == '"' {
			var s string
			if err := json.Unmarshal(trimmed, &s); err == nil {
				if s == "" {
					continue
				}
				val := s
				return &val
			}
			continue
		}
		val := string(trimmed)
		if val != "" {
			return &val
		}
	}
	return nil
}

func readInt64(m map[string]json.RawMessage, keys ...string) (int64, error) {
	for _, k := range keys {
		raw, ok := m[k]
		if !ok || isNullOrEmpty(raw) {
			continue
		}
		return parseInt64Value(raw)
	}
	return 0, nil
}

func parseInt64Value(raw json.RawMessage) (int64, error) {
	trimmed := bytes.TrimSpace(raw)
	if len(trimmed) == 0 || bytes.Equal(trimmed, []byte("null")) {
		return 0, nil
	}
	if trimmed[0] == '"' {
		var s string
		if err := json.Unmarshal(trimmed, &s); err != nil {
			return 0, err
		}
		s = strings.TrimSpace(s)
		if s == "" {
			return 0, nil
		}
		return strconv.ParseInt(s, 10, 64)
	}
	var n json.Number
	dec := json.NewDecoder(bytes.NewReader(trimmed))
	dec.UseNumber()
	if err := dec.Decode(&n); err != nil {
		return 0, err
	}
	if v, err := n.Int64(); err == nil {
		return v, nil
	}
	f, err := n.Float64()
	if err != nil {
		return 0, err
	}
	return int64(f), nil
}

func readBool(m map[string]json.RawMessage, keys ...string) (bool, error) {
	for _, k := range keys {
		raw, ok := m[k]
		if !ok || isNullOrEmpty(raw) {
			continue
		}
		return parseBoolValue(raw)
	}
	return false, nil
}

func parseBoolValue(raw json.RawMessage) (bool, error) {
	trimmed := bytes.TrimSpace(raw)
	if len(trimmed) == 0 || bytes.Equal(trimmed, []byte("null")) {
		return false, nil
	}
	if bytes.Equal(trimmed, []byte("true")) {
		return true, nil
	}
	if bytes.Equal(trimmed, []byte("false")) {
		return false, nil
	}
	if trimmed[0] == '"' {
		var s string
		if err := json.Unmarshal(trimmed, &s); err != nil {
			return false, err
		}
		switch strings.ToLower(strings.TrimSpace(s)) {
		case "true", "1":
			return true, nil
		case "false", "0", "":
			return false, nil
		default:
			return false, fmt.Errorf("unexpected boolean string %q", s)
		}
	}
	v, err := parseInt64Value(trimmed)
	if err != nil {
		return false, err
	}
	switch v {
	case 1:
		return true, nil
	case 0:
		return false, nil
	default:
		return false, fmt.Errorf("unexpected boolean number %d", v)
	}
}

func parseObject(raw json.RawMessage, apiKey, label string) (map[string]json.RawMessage, error) {
	var m map[string]json.RawMessage
	if err := json.Unmarshal(raw, &m); err != nil || m == nil {
		return nil, &domain.APIError{
			Message:     fmt.Sprintf("Unexpected %s payload: expected JSON object.", label),
			Status:      200,
			BodySnippet: CreateSnippet(raw, apiKey, DefaultSnippetMaxLen),
		}
	}
	return m, nil
}

func parseFileListItem(raw json.RawMessage, apiKey string) (domain.FileListItem, error) {
	m, err := parseObject(raw, apiKey, "file list item")
	if err != nil {
		return domain.FileListItem{}, err
	}
	canPlay, err := readBool(m, "canplay")
	if err != nil {
		return domain.FileListItem{}, &domain.APIError{Message: fmt.Sprintf("invalid canplay: %v", err), Status: 200}
	}
	length, err := readInt64(m, "length")
	if err != nil {
		return domain.FileListItem{}, &domain.APIError{Message: fmt.Sprintf("invalid length: %v", err), Status: 200}
	}
	views, err := readInt64(m, "views")
	if err != nil {
		return domain.FileListItem{}, &domain.APIError{Message: fmt.Sprintf("invalid views: %v", err), Status: 200}
	}
	isPublic, err := readBool(m, "public")
	if err != nil {
		return domain.FileListItem{}, &domain.APIError{Message: fmt.Sprintf("invalid public: %v", err), Status: 200}
	}
	return domain.FileListItem{
		DownloadURL: readString(m, "download_url"),
		SingleImg:   readString(m, "single_img"),
		FileCode:    readString(m, "file_code", "filecode"),
		CanPlay:     canPlay,
		Length:      length,
		Views:       views,
		Uploaded:    readString(m, "uploaded"),
		IsPublic:    isPublic,
		FolderID:    readString(m, "fld_id", "folder_id"),
		Title:       readString(m, "title"),
	}, nil
}

func parseFileListSlice(raw json.RawMessage, apiKey string) ([]domain.FileListItem, error) {
	if isNullOrEmpty(raw) {
		return []domain.FileListItem{}, nil
	}
	var items []json.RawMessage
	if err := json.Unmarshal(raw, &items); err != nil {
		return nil, &domain.APIError{
			Message:     "Unexpected files array payload.",
			Status:      200,
			BodySnippet: CreateSnippet(raw, apiKey, DefaultSnippetMaxLen),
		}
	}
	out := make([]domain.FileListItem, 0, len(items))
	for _, it := range items {
		parsed, err := parseFileListItem(it, apiKey)
		if err != nil {
			return nil, err
		}
		out = append(out, parsed)
	}
	return out, nil
}

// ParseAccountInfo parses GET /account/info including premim_expire typo fallback and storage_left quirks.
func ParseAccountInfo(resp *domain.HTTPResponse, apiKey string) (*domain.AccountInfo, error) {
	env, _, err := ParseEnvelope(resp, apiKey)
	if err != nil {
		return nil, err
	}
	r, err := parseObject(env["result"], apiKey, "account/info result")
	if err != nil {
		return nil, err
	}
	storageUsed, err := readInt64(r, "storage_used")
	if err != nil {
		return nil, &domain.APIError{Message: fmt.Sprintf("invalid storage_used: %v", err), Status: 200}
	}
	var storageLeft *int64
	var isUnlimited bool
	if rawLeft, ok := r["storage_left"]; ok && !isNullOrEmpty(rawLeft) {
		trimmed := bytes.TrimSpace(rawLeft)
		if trimmed[0] == '"' {
			var s string
			if err := json.Unmarshal(trimmed, &s); err == nil && strings.EqualFold(strings.TrimSpace(s), "unlimited") {
				isUnlimited = true
			} else {
				v, err := parseInt64Value(trimmed)
				if err != nil {
					return nil, &domain.APIError{Message: fmt.Sprintf("invalid storage_left: %v", err), Status: 200}
				}
				storageLeft = &v
			}
		} else {
			v, err := parseInt64Value(trimmed)
			if err != nil {
				return nil, &domain.APIError{Message: fmt.Sprintf("invalid storage_left: %v", err), Status: 200}
			}
			storageLeft = &v
		}
	}
	return &domain.AccountInfo{
		Email:              readString(r, "email"),
		Balance:            readString(r, "balance"),
		StorageUsed:        storageUsed,
		StorageLeft:        storageLeft,
		IsStorageUnlimited: isUnlimited,
		PremiumExpire:      readNullableString(r, "premim_expire", "premium_expire"),
	}, nil
}

// ParseAccountStats parses GET /account/stats including the empty object {} quirk.
func ParseAccountStats(resp *domain.HTTPResponse, apiKey string) ([]domain.AccountStat, error) {
	env, _, err := ParseEnvelope(resp, apiKey)
	if err != nil {
		return nil, err
	}
	res := bytes.TrimSpace(env["result"])
	if len(res) == 0 || bytes.Equal(res, []byte("null")) {
		return []domain.AccountStat{}, nil
	}
	if res[0] == '{' {
		var obj map[string]json.RawMessage
		if err := json.Unmarshal(res, &obj); err != nil {
			return nil, &domain.APIError{Message: "Invalid account/stats result object.", Status: 200, BodySnippet: CreateSnippet(res, apiKey, DefaultSnippetMaxLen)}
		}
		if len(obj) == 0 {
			return []domain.AccountStat{}, nil
		}
		return nil, &domain.APIError{Message: "Unexpected non-empty object for account/stats result.", Status: 200, BodySnippet: CreateSnippet(res, apiKey, DefaultSnippetMaxLen)}
	}
	var rawItems []json.RawMessage
	if err := json.Unmarshal(res, &rawItems); err != nil {
		return nil, &domain.APIError{Message: "Unexpected account/stats result type.", Status: 200, BodySnippet: CreateSnippet(res, apiKey, DefaultSnippetMaxLen)}
	}
	out := make([]domain.AccountStat, 0, len(rawItems))
	for _, item := range rawItems {
		m, err := parseObject(item, apiKey, "account stat")
		if err != nil {
			return nil, err
		}
		downloads, err := readInt64(m, "downloads")
		if err != nil {
			return nil, &domain.APIError{Message: fmt.Sprintf("invalid downloads: %v", err), Status: 200}
		}
		views, err := readInt64(m, "views")
		if err != nil {
			return nil, &domain.APIError{Message: fmt.Sprintf("invalid views: %v", err), Status: 200}
		}
		out = append(out, domain.AccountStat{
			ProfitViews: readString(m, "profit_views"),
			Downloads:   downloads,
			Views:       views,
			Day:         readString(m, "day"),
			ProfitTotal: readString(m, "profit_total"),
		})
	}
	return out, nil
}

// ParseDmcaList parses GET /dmca/list.
func ParseDmcaList(resp *domain.HTTPResponse, apiKey string) ([]domain.DmcaItem, error) {
	env, _, err := ParseEnvelope(resp, apiKey)
	if err != nil {
		return nil, err
	}
	res := bytes.TrimSpace(env["result"])
	if len(res) == 0 || bytes.Equal(res, []byte("null")) {
		return []domain.DmcaItem{}, nil
	}
	var rawItems []json.RawMessage
	if err := json.Unmarshal(res, &rawItems); err != nil {
		return nil, &domain.APIError{Message: "Unexpected dmca/list result.", Status: 200, BodySnippet: CreateSnippet(res, apiKey, DefaultSnippetMaxLen)}
	}
	out := make([]domain.DmcaItem, 0, len(rawItems))
	for _, item := range rawItems {
		m, err := parseObject(item, apiKey, "dmca item")
		if err != nil {
			return nil, err
		}
		out = append(out, domain.DmcaItem{
			ReportedOn:        readString(m, "reported_on"),
			ProtectedDownload: readString(m, "protected_download"),
			ProtectedEmbed:    readString(m, "protected_embed"),
			FileCode:          readString(m, "file_code", "filecode"),
			FolderID:          readString(m, "fld_id", "folder_id"),
			DisabledOn:        readString(m, "disabled_on"),
		})
	}
	return out, nil
}

// ParseUploadServer parses GET /upload/server.
func ParseUploadServer(resp *domain.HTTPResponse, apiKey string) (*domain.UploadServer, error) {
	env, _, err := ParseEnvelope(resp, apiKey)
	if err != nil {
		return nil, err
	}
	u := readString(env, "result")
	if strings.TrimSpace(u) == "" {
		return nil, &domain.APIError{Message: "upload/server returned an empty upload server URL.", Status: 200}
	}
	return &domain.UploadServer{URL: u}, nil
}

// ParseUploadedFiles parses POST {uploadServerUrl}.
func ParseUploadedFiles(resp *domain.HTTPResponse, apiKey string) ([]domain.UploadedFile, error) {
	env, _, err := ParseEnvelope(resp, apiKey)
	if err != nil {
		return nil, err
	}
	res := bytes.TrimSpace(env["result"])
	if len(res) == 0 || bytes.Equal(res, []byte("null")) {
		return []domain.UploadedFile{}, nil
	}
	var rawItems []json.RawMessage
	if err := json.Unmarshal(res, &rawItems); err != nil {
		return nil, &domain.APIError{Message: "Unexpected upload result.", Status: 200, BodySnippet: CreateSnippet(res, apiKey, DefaultSnippetMaxLen)}
	}
	out := make([]domain.UploadedFile, 0, len(rawItems))
	for _, item := range rawItems {
		m, err := parseObject(item, apiKey, "uploaded file")
		if err != nil {
			return nil, err
		}
		status, _ := parseStatusCode(m["status"])
		canPlay, err := readBool(m, "canplay")
		if err != nil {
			return nil, &domain.APIError{Message: fmt.Sprintf("invalid canplay: %v", err), Status: 200}
		}
		size, err := readInt64(m, "size")
		if err != nil {
			return nil, &domain.APIError{Message: fmt.Sprintf("invalid size: %v", err), Status: 200}
		}
		length, err := readInt64(m, "length")
		if err != nil {
			return nil, &domain.APIError{Message: fmt.Sprintf("invalid length: %v", err), Status: 200}
		}
		out = append(out, domain.UploadedFile{
			DownloadURL:       readString(m, "download_url"),
			SingleImg:         readString(m, "single_img"),
			Status:            status,
			FileCode:          readString(m, "filecode", "file_code"),
			SplashImg:         readString(m, "splash_img"),
			CanPlay:           canPlay,
			Size:              size,
			Length:            length,
			Uploaded:          readString(m, "uploaded"),
			ProtectedEmbed:    readString(m, "protected_embed"),
			ProtectedDownload: readString(m, "protected_dl", "protected_download"),
			Title:             readString(m, "title"),
		})
	}
	return out, nil
}

// ParseClonedFile parses GET /file/clone.
func ParseClonedFile(resp *domain.HTTPResponse, apiKey string) (*domain.ClonedFile, error) {
	env, _, err := ParseEnvelope(resp, apiKey)
	if err != nil {
		return nil, err
	}
	r, err := parseObject(env["result"], apiKey, "file/clone result")
	if err != nil {
		return nil, err
	}
	return &domain.ClonedFile{
		EmbedURL:          readString(r, "embed_url"),
		DownloadURL:       readString(r, "download_url"),
		ProtectedDownload: readString(r, "protected_download", "protected_dl"),
		ProtectedEmbed:    readString(r, "protected_embed"),
		FileCode:          readString(r, "filecode", "file_code"),
	}, nil
}

// ParseRemoteUploadAdded parses GET /upload/url including top-level slot fields.
func ParseRemoteUploadAdded(resp *domain.HTTPResponse, apiKey string) (*domain.RemoteUploadAdded, error) {
	env, _, err := ParseEnvelope(resp, apiKey)
	if err != nil {
		return nil, err
	}
	r, err := parseObject(env["result"], apiKey, "upload/url result")
	if err != nil {
		return nil, err
	}
	totalSlots, err := readInt64(env, "total_slots")
	if err != nil {
		return nil, &domain.APIError{Message: fmt.Sprintf("invalid total_slots: %v", err), Status: 200}
	}
	usedSlots, err := readInt64(env, "used_slots")
	if err != nil {
		return nil, &domain.APIError{Message: fmt.Sprintf("invalid used_slots: %v", err), Status: 200}
	}
	return &domain.RemoteUploadAdded{
		FileCode:   readString(r, "filecode", "file_code"),
		NewTitle:   readString(env, "new_title"),
		TotalSlots: totalSlots,
		UsedSlots:  usedSlots,
	}, nil
}

// ParseRemoteUploadItems parses GET /urlupload/list and GET /urlupload/status.
func ParseRemoteUploadItems(resp *domain.HTTPResponse, apiKey string) ([]domain.RemoteUploadItem, error) {
	env, _, err := ParseEnvelope(resp, apiKey)
	if err != nil {
		return nil, err
	}
	res := bytes.TrimSpace(env["result"])
	if len(res) == 0 || bytes.Equal(res, []byte("null")) {
		return []domain.RemoteUploadItem{}, nil
	}
	var rawItems []json.RawMessage
	if err := json.Unmarshal(res, &rawItems); err != nil {
		return nil, &domain.APIError{Message: "Unexpected urlupload result.", Status: 200, BodySnippet: CreateSnippet(res, apiKey, DefaultSnippetMaxLen)}
	}
	out := make([]domain.RemoteUploadItem, 0, len(rawItems))
	for _, item := range rawItems {
		m, err := parseObject(item, apiKey, "remote upload item")
		if err != nil {
			return nil, err
		}
		bytesTotal, err := readInt64(m, "bytes_total")
		if err != nil {
			return nil, &domain.APIError{Message: fmt.Sprintf("invalid bytes_total: %v", err), Status: 200}
		}
		bytesDownloaded, err := readInt64(m, "bytes_downloaded")
		if err != nil {
			return nil, &domain.APIError{Message: fmt.Sprintf("invalid bytes_downloaded: %v", err), Status: 200}
		}
		out = append(out, domain.RemoteUploadItem{
			BytesTotal:      bytesTotal,
			Created:         readString(m, "created"),
			RemoteURL:       readString(m, "remote_url"),
			Status:          readString(m, "status"),
			FileCode:        readString(m, "file_code", "filecode"),
			BytesDownloaded: bytesDownloaded,
			FolderID:        readString(m, "folder_id", "fld_id"),
		})
	}
	return out, nil
}

// ParseRemoteUploadSlots parses GET /urlupload/slots.
func ParseRemoteUploadSlots(resp *domain.HTTPResponse, apiKey string) (*domain.RemoteUploadSlots, error) {
	env, _, err := ParseEnvelope(resp, apiKey)
	if err != nil {
		return nil, err
	}
	totalSlots, err := readInt64(env, "total_slots")
	if err != nil {
		return nil, &domain.APIError{Message: fmt.Sprintf("invalid total_slots: %v", err), Status: 200}
	}
	usedSlots, err := readInt64(env, "used_slots")
	if err != nil {
		return nil, &domain.APIError{Message: fmt.Sprintf("invalid used_slots: %v", err), Status: 200}
	}
	return &domain.RemoteUploadSlots{
		TotalSlots: totalSlots,
		UsedSlots:  usedSlots,
	}, nil
}

// ParseRemoteUploadActionResult parses GET /urlupload/actions (no result payload).
func ParseRemoteUploadActionResult(resp *domain.HTTPResponse, apiKey string) (*domain.RemoteUploadActionResult, error) {
	_, meta, err := ParseEnvelope(resp, apiKey)
	if err != nil {
		return nil, err
	}
	return &domain.RemoteUploadActionResult{
		Msg:        meta.Msg,
		Status:     meta.Status,
		ServerTime: meta.ServerTime,
	}, nil
}

// ParseCreatedFolder parses GET /folder/create.
func ParseCreatedFolder(resp *domain.HTTPResponse, apiKey string) (*domain.CreatedFolder, error) {
	env, _, err := ParseEnvelope(resp, apiKey)
	if err != nil {
		return nil, err
	}
	r, err := parseObject(env["result"], apiKey, "folder/create result")
	if err != nil {
		return nil, err
	}
	return &domain.CreatedFolder{
		FolderID: readString(r, "fld_id", "folder_id"),
	}, nil
}

// ParseBoolResult parses boolean / string-boolean results for rename/move endpoints.
func ParseBoolResult(resp *domain.HTTPResponse, apiKey string) (bool, error) {
	env, _, err := ParseEnvelope(resp, apiKey)
	if err != nil {
		return false, err
	}
	val, err := parseBoolValue(env["result"])
	if err != nil {
		return false, &domain.APIError{
			Message:     fmt.Sprintf("Unexpected boolean result: %v", err),
			Status:      200,
			BodySnippet: CreateSnippet(env["result"], apiKey, DefaultSnippetMaxLen),
		}
	}
	return val, nil
}

// ParseFolderContents parses GET /folder/list normalizing omitted/null folders and files to empty slices.
func ParseFolderContents(resp *domain.HTTPResponse, apiKey string) (*domain.FolderContents, error) {
	env, _, err := ParseEnvelope(resp, apiKey)
	if err != nil {
		return nil, err
	}
	r, err := parseObject(env["result"], apiKey, "folder/list result")
	if err != nil {
		return nil, err
	}
	folders := []domain.FolderItem{}
	if rawFolders, ok := r["folders"]; ok && !isNullOrEmpty(rawFolders) {
		var list []json.RawMessage
		if err := json.Unmarshal(rawFolders, &list); err != nil {
			return nil, &domain.APIError{Message: "Unexpected folders array.", Status: 200, BodySnippet: CreateSnippet(rawFolders, apiKey, DefaultSnippetMaxLen)}
		}
		folders = make([]domain.FolderItem, 0, len(list))
		for _, item := range list {
			m, err := parseObject(item, apiKey, "folder item")
			if err != nil {
				return nil, err
			}
			folders = append(folders, domain.FolderItem{
				Name:     readString(m, "name"),
				Code:     readString(m, "code"),
				FolderID: readString(m, "fld_id", "folder_id"),
			})
		}
	}
	files, err := parseFileListSlice(r["files"], apiKey)
	if err != nil {
		return nil, err
	}
	return &domain.FolderContents{
		Folders: folders,
		Files:   files,
	}, nil
}

// ParseFileListPage parses GET /file/list.
func ParseFileListPage(resp *domain.HTTPResponse, apiKey string) (*domain.FileListPage, error) {
	env, _, err := ParseEnvelope(resp, apiKey)
	if err != nil {
		return nil, err
	}
	r, err := parseObject(env["result"], apiKey, "file/list result")
	if err != nil {
		return nil, err
	}
	totalPages, err := readInt64(r, "total_pages")
	if err != nil {
		return nil, &domain.APIError{Message: fmt.Sprintf("invalid total_pages: %v", err), Status: 200}
	}
	resultsTotal, err := readInt64(r, "results_total")
	if err != nil {
		return nil, &domain.APIError{Message: fmt.Sprintf("invalid results_total: %v", err), Status: 200}
	}
	results, err := readInt64(r, "results")
	if err != nil {
		return nil, &domain.APIError{Message: fmt.Sprintf("invalid results: %v", err), Status: 200}
	}
	files, err := parseFileListSlice(r["files"], apiKey)
	if err != nil {
		return nil, err
	}
	return &domain.FileListPage{
		TotalPages:   totalPages,
		ResultsTotal: resultsTotal,
		Results:      results,
		Files:        files,
	}, nil
}

// ParseFileStatusList parses GET /file/check.
func ParseFileStatusList(resp *domain.HTTPResponse, apiKey string) ([]domain.FileStatusItem, error) {
	env, _, err := ParseEnvelope(resp, apiKey)
	if err != nil {
		return nil, err
	}
	res := bytes.TrimSpace(env["result"])
	if len(res) == 0 || bytes.Equal(res, []byte("null")) {
		return []domain.FileStatusItem{}, nil
	}
	var rawItems []json.RawMessage
	if err := json.Unmarshal(res, &rawItems); err != nil {
		return nil, &domain.APIError{Message: "Unexpected file/check result.", Status: 200, BodySnippet: CreateSnippet(res, apiKey, DefaultSnippetMaxLen)}
	}
	out := make([]domain.FileStatusItem, 0, len(rawItems))
	for _, item := range rawItems {
		m, err := parseObject(item, apiKey, "file status item")
		if err != nil {
			return nil, err
		}
		out = append(out, domain.FileStatusItem{
			Status:   readString(m, "status"),
			FileCode: readString(m, "filecode", "file_code"),
		})
	}
	return out, nil
}

// ParseFileInfoList parses GET /file/info.
func ParseFileInfoList(resp *domain.HTTPResponse, apiKey string) ([]domain.FileInfoItem, error) {
	env, _, err := ParseEnvelope(resp, apiKey)
	if err != nil {
		return nil, err
	}
	res := bytes.TrimSpace(env["result"])
	if len(res) == 0 || bytes.Equal(res, []byte("null")) {
		return []domain.FileInfoItem{}, nil
	}
	var rawItems []json.RawMessage
	if err := json.Unmarshal(res, &rawItems); err != nil {
		return nil, &domain.APIError{Message: "Unexpected file/info result.", Status: 200, BodySnippet: CreateSnippet(res, apiKey, DefaultSnippetMaxLen)}
	}
	out := make([]domain.FileInfoItem, 0, len(rawItems))
	for _, item := range rawItems {
		m, err := parseObject(item, apiKey, "file info item")
		if err != nil {
			return nil, err
		}
		status, _ := parseStatusCode(m["status"])
		canPlay, err := readBool(m, "canplay")
		if err != nil {
			return nil, &domain.APIError{Message: fmt.Sprintf("invalid canplay: %v", err), Status: 200}
		}
		size, err := readInt64(m, "size")
		if err != nil {
			return nil, &domain.APIError{Message: fmt.Sprintf("invalid size: %v", err), Status: 200}
		}
		views, err := readInt64(m, "views")
		if err != nil {
			return nil, &domain.APIError{Message: fmt.Sprintf("invalid views: %v", err), Status: 200}
		}
		length, err := readInt64(m, "length")
		if err != nil {
			return nil, &domain.APIError{Message: fmt.Sprintf("invalid length: %v", err), Status: 200}
		}
		out = append(out, domain.FileInfoItem{
			SingleImg:         readString(m, "single_img"),
			Status:            status,
			FileCode:          readString(m, "filecode", "file_code"),
			SplashImg:         readString(m, "splash_img"),
			CanPlay:           canPlay,
			Size:              size,
			Views:             views,
			Length:            length,
			Uploaded:          readString(m, "uploaded"),
			LastView:          readNullableString(m, "last_view"),
			ProtectedEmbed:    readString(m, "protected_embed"),
			ProtectedDownload: readString(m, "protected_dl", "protected_download"),
			Title:             readString(m, "title"),
		})
	}
	return out, nil
}

// ParseFileImageList parses GET /file/image.
func ParseFileImageList(resp *domain.HTTPResponse, apiKey string) ([]domain.FileImageItem, error) {
	env, _, err := ParseEnvelope(resp, apiKey)
	if err != nil {
		return nil, err
	}
	res := bytes.TrimSpace(env["result"])
	if len(res) == 0 || bytes.Equal(res, []byte("null")) {
		return []domain.FileImageItem{}, nil
	}
	var rawItems []json.RawMessage
	if err := json.Unmarshal(res, &rawItems); err != nil {
		return nil, &domain.APIError{Message: "Unexpected file/image result.", Status: 200, BodySnippet: CreateSnippet(res, apiKey, DefaultSnippetMaxLen)}
	}
	out := make([]domain.FileImageItem, 0, len(rawItems))
	for _, item := range rawItems {
		m, err := parseObject(item, apiKey, "file image item")
		if err != nil {
			return nil, err
		}
		status, _ := parseStatusCode(m["status"])
		out = append(out, domain.FileImageItem{
			Status:    status,
			FileCode:  readString(m, "filecode", "file_code"),
			Title:     readString(m, "title"),
			SingleImg: readString(m, "single_img"),
			ThumbImg:  readString(m, "thumb_img"),
			SplashImg: readString(m, "splash_img"),
		})
	}
	return out, nil
}

// ParseSearchVideos implements the strict quirk #7 parser for GET /search/videos.
// Only array, null/omitted, "", "true", "false", or empty {} normalize to [].
// Arbitrary non-empty strings/objects return *APIError with exact-key redaction.
func ParseSearchVideos(resp *domain.HTTPResponse, apiKey string) ([]domain.FileListItem, error) {
	env, _, err := ParseEnvelope(resp, apiKey)
	if err != nil {
		return nil, err
	}
	res := bytes.TrimSpace(env["result"])
	if len(res) == 0 || bytes.Equal(res, []byte("null")) {
		return []domain.FileListItem{}, nil
	}
	switch res[0] {
	case '[':
		return parseFileListSlice(res, apiKey)
	case '{':
		var obj map[string]json.RawMessage
		if err := json.Unmarshal(res, &obj); err != nil {
			snippet := CreateSnippet(res, apiKey, DefaultSnippetMaxLen)
			return nil, &domain.APIError{
				Message:     fmt.Sprintf("Unexpected search/videos result object: %s", snippet),
				Status:      200,
				BodySnippet: snippet,
			}
		}
		if len(obj) == 0 {
			return []domain.FileListItem{}, nil
		}
		snippet := CreateSnippet(res, apiKey, DefaultSnippetMaxLen)
		return nil, &domain.APIError{
			Message:     fmt.Sprintf("Unexpected non-empty object result for search/videos: %s", snippet),
			Status:      200,
			BodySnippet: snippet,
		}
	case '"':
		var s string
		if err := json.Unmarshal(res, &s); err != nil {
			snippet := CreateSnippet(res, apiKey, DefaultSnippetMaxLen)
			return nil, &domain.APIError{
				Message:     fmt.Sprintf("Unexpected string result for search/videos: %s", snippet),
				Status:      200,
				BodySnippet: snippet,
			}
		}
		switch strings.ToLower(strings.TrimSpace(s)) {
		case "", "true", "false":
			return []domain.FileListItem{}, nil
		default:
			snippet := CreateSnippet([]byte(s), apiKey, DefaultSnippetMaxLen)
			return nil, &domain.APIError{
				Message:     fmt.Sprintf("Unexpected string result for search/videos: %s", snippet),
				Status:      200,
				BodySnippet: snippet,
			}
		}
	default:
		snippet := CreateSnippet(res, apiKey, DefaultSnippetMaxLen)
		return nil, &domain.APIError{
			Message:     fmt.Sprintf("Unexpected result type for search/videos: %s", snippet),
			Status:      200,
			BodySnippet: snippet,
		}
	}
}
