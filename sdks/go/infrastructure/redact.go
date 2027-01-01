package infrastructure

import (
	"context"
	"errors"
	"net"
	"net/url"
	"regexp"
	"strings"
	"unicode/utf8"
)

const (
	// RedactedPlaceholder replaces secret API key values in strings and logs.
	RedactedPlaceholder = "[REDACTED]"
	// DefaultSnippetMaxLen is the default max rune length for error body snippets.
	DefaultSnippetMaxLen = 300
)

var (
	jsonKeyPattern = regexp.MustCompile(`(?i)("(?:api_key|key)"\s*:\s*")((?:\\.|[^"\\])*)(")`)
	formKeyPattern = regexp.MustCompile(`(?i)((?:^|[\s,;&?])(?:api_key|key)=)([^&\s"'#,]*)`)
	bareKeyPattern = regexp.MustCompile(`(\?)([^=&\s"'#]+)(?:$|[\s"'#])`)
)

// RedactAPIKey masks API key values across query parameters, bare ?{api_key},
// form fields, JSON fields (preserving closing quotes), and exact key occurrences.
func RedactAPIKey(input, apiKey string) string {
	if input == "" {
		return ""
	}
	out := input
	if apiKey != "" {
		out = strings.ReplaceAll(out, apiKey, RedactedPlaceholder)
		if escaped := url.QueryEscape(apiKey); escaped != apiKey {
			out = strings.ReplaceAll(out, escaped, RedactedPlaceholder)
		}
	}
	out = jsonKeyPattern.ReplaceAllString(out, "${1}"+RedactedPlaceholder+"${3}")
	out = formKeyPattern.ReplaceAllString(out, "${1}"+RedactedPlaceholder)
	out = bareKeyPattern.ReplaceAllStringFunc(out, func(m string) string {
		last := m[len(m)-1]
		if last == ' ' || last == '\t' || last == '\n' || last == '\r' || last == '"' || last == '\'' || last == '#' {
			return "?" + RedactedPlaceholder + string(last)
		}
		return "?" + RedactedPlaceholder
	})
	return out
}

// CreateSnippet redacts any API key material first, then trims and truncates body to maxLen runes.
func CreateSnippet(body []byte, apiKey string, maxLen int) string {
	if len(body) == 0 {
		return ""
	}
	if maxLen <= 0 {
		maxLen = DefaultSnippetMaxLen
	}
	redacted := strings.TrimSpace(RedactAPIKey(string(body), apiKey))
	if redacted == "" {
		return ""
	}
	if utf8.RuneCountInString(redacted) <= maxLen {
		return redacted
	}
	runes := []rune(redacted)
	return string(runes[:maxLen]) + "..."
}

// SanitizeTransportError removes any raw *url.Error wrapper so unredacted URLs
// containing ?key= can never leak via Error() or Unwrap().
// Returns (sanitizedMessage, isTimeout, safeCause).
func SanitizeTransportError(err error, apiKey string) (string, bool, error) {
	if err == nil {
		return "", false, nil
	}
	msg := RedactAPIKey(err.Error(), apiKey)

	isTimeout := errors.Is(err, context.DeadlineExceeded)
	if !isTimeout {
		var netErr net.Error
		if errors.As(err, &netErr) && netErr.Timeout() {
			isTimeout = true
		}
	}

	var safeCause error
	switch {
	case errors.Is(err, context.Canceled):
		safeCause = context.Canceled
	case errors.Is(err, context.DeadlineExceeded):
		safeCause = context.DeadlineExceeded
	default:
		safeCause = nil
	}
	return msg, isTimeout, safeCause
}
