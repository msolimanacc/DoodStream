package application

import (
	"fmt"
	"net/url"
	"regexp"
	"strings"
	"time"

	"github.com/msolimanacc/DoodStream/sdks/go/domain"
)

var (
	isoDatePattern   = regexp.MustCompile(`^\d{4}-\d{2}-\d{2}$`)
	timestampPattern = regexp.MustCompile(`^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$`)
)

func requireNonEmpty(value, paramName string) (string, error) {
	trimmed := strings.TrimSpace(value)
	if trimmed == "" {
		return "", &domain.ValidationError{Param: paramName, Message: fmt.Sprintf("%s must not be empty", paramName)}
	}
	return trimmed, nil
}

func requirePositiveInt(value int, paramName string) error {
	if value <= 0 {
		return &domain.ValidationError{Param: paramName, Message: fmt.Sprintf("%s must be greater than 0", paramName)}
	}
	return nil
}

func requireRangeInt(value, min, max int, paramName string) error {
	if value < min || value > max {
		return &domain.ValidationError{Param: paramName, Message: fmt.Sprintf("%s must be between %d and %d", paramName, min, max)}
	}
	return nil
}

func validateISODate(value, paramName string) (string, error) {
	trimmed := strings.TrimSpace(value)
	if !isoDatePattern.MatchString(trimmed) {
		return "", &domain.ValidationError{Param: paramName, Message: fmt.Sprintf("%s must be in YYYY-MM-DD format", paramName)}
	}
	if _, err := time.Parse("2006-01-02", trimmed); err != nil {
		return "", &domain.ValidationError{Param: paramName, Message: fmt.Sprintf("%s must be a valid calendar date (YYYY-MM-DD)", paramName)}
	}
	return trimmed, nil
}

func validateCreatedTimestamp(value string) (string, error) {
	trimmed := strings.TrimSpace(value)
	if trimmed == "" {
		return "", &domain.ValidationError{Param: "created", Message: "created timestamp must not be empty or whitespace"}
	}
	if !timestampPattern.MatchString(trimmed) {
		return "", &domain.ValidationError{Param: "created", Message: "created timestamp must be in YYYY-MM-DD HH:MM:SS format"}
	}
	if _, err := time.Parse("2006-01-02 15:04:05", trimmed); err != nil {
		return "", &domain.ValidationError{Param: "created", Message: "created timestamp must be a valid calendar date and time (YYYY-MM-DD HH:MM:SS)"}
	}
	return trimmed, nil
}

func validateHTTPURL(value, paramName string) (string, error) {
	trimmed, err := requireNonEmpty(value, paramName)
	if err != nil {
		return "", err
	}
	u, err := url.Parse(trimmed)
	if err != nil || (u.Scheme != "http" && u.Scheme != "https") || u.Host == "" {
		return "", &domain.ValidationError{Param: paramName, Message: fmt.Sprintf("%s must be an absolute http or https URL", paramName)}
	}
	return trimmed, nil
}

func validateFileCodes(codes []string) (string, error) {
	if len(codes) == 0 {
		return "", &domain.ValidationError{Param: "fileCodes", Message: "at least one file code is required"}
	}
	cleaned := make([]string, 0, len(codes))
	for _, c := range codes {
		trimmed := strings.TrimSpace(c)
		if trimmed == "" {
			return "", &domain.ValidationError{Param: "fileCodes", Message: "file code entries must not be empty"}
		}
		cleaned = append(cleaned, trimmed)
	}
	return strings.Join(cleaned, ","), nil
}
