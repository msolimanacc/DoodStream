package application

import (
	"context"
	"strconv"

	"github.com/msolimanacc/DoodStream/sdks/go/domain"
	"github.com/msolimanacc/DoodStream/sdks/go/infrastructure"
)

// AccountService covers Account and DMCA endpoints.
type AccountService struct {
	transport domain.HTTPTransport
	apiKey    string
}

// NewAccountService creates an AccountService.
func NewAccountService(transport domain.HTTPTransport, apiKey string) *AccountService {
	return &AccountService{transport: transport, apiKey: apiKey}
}

// GetInfo calls GET /account/info.
func (s *AccountService) GetInfo(ctx context.Context) (*domain.AccountInfo, error) {
	resp, err := s.transport.Get(ctx, "/account/info", nil, true)
	if err != nil {
		return nil, err
	}
	return infrastructure.ParseAccountInfo(resp, s.apiKey)
}

// GetStats calls GET /account/stats.
func (s *AccountService) GetStats(ctx context.Context, opts *domain.AccountStatsOptions) ([]domain.AccountStat, error) {
	query := map[string]string{}
	if opts != nil {
		if opts.Last != nil {
			if err := requirePositiveInt(*opts.Last, "last"); err != nil {
				return nil, err
			}
			query["last"] = strconv.Itoa(*opts.Last)
		}
		if opts.FromDate != "" {
			d, err := validateISODate(opts.FromDate, "from_date")
			if err != nil {
				return nil, err
			}
			query["from_date"] = d
		}
		if opts.ToDate != "" {
			d, err := validateISODate(opts.ToDate, "to_date")
			if err != nil {
				return nil, err
			}
			query["to_date"] = d
		}
	}
	resp, err := s.transport.Get(ctx, "/account/stats", query, true)
	if err != nil {
		return nil, err
	}
	return infrastructure.ParseAccountStats(resp, s.apiKey)
}

// ListDmca calls GET /dmca/list.
func (s *AccountService) ListDmca(ctx context.Context, opts *domain.DmcaListOptions) ([]domain.DmcaItem, error) {
	query := map[string]string{}
	if opts != nil {
		if opts.PerPage != nil {
			if err := requirePositiveInt(*opts.PerPage, "per_page"); err != nil {
				return nil, err
			}
			query["per_page"] = strconv.Itoa(*opts.PerPage)
		}
		if opts.Page != nil {
			if err := requirePositiveInt(*opts.Page, "page"); err != nil {
				return nil, err
			}
			query["page"] = strconv.Itoa(*opts.Page)
		}
	}
	resp, err := s.transport.Get(ctx, "/dmca/list", query, true)
	if err != nil {
		return nil, err
	}
	return infrastructure.ParseDmcaList(resp, s.apiKey)
}
