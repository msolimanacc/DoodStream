<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Application;

use DoodStream\Sdk\Domain\AccountInfo;
use DoodStream\Sdk\Domain\AccountStat;
use DoodStream\Sdk\Domain\DmcaItem;
use DoodStream\Sdk\Domain\HttpTransportInterface;
use DoodStream\Sdk\Infrastructure\DoodStreamJson;

final class AccountService
{
    public function __construct(
        private readonly HttpTransportInterface $transport,
        #[\SensitiveParameter]
        private readonly string $apiKey,
        private readonly int $maxErrorSnippetLength = 256,
    ) {}

    /** @return array<string, mixed> */
    public function __debugInfo(): array
    {
        return [
            'transport' => $this->transport,
            'apiKey' => '[REDACTED]',
            'maxErrorSnippetLength' => $this->maxErrorSnippetLength,
        ];
    }

    public function getInfo(): AccountInfo
    {
        $response = $this->transport->get('/account/info', [], true);
        return DoodStreamJson::parseAccountInfo($response, $this->apiKey, $this->maxErrorSnippetLength);
    }

    /**
     * @return list<AccountStat>
     */
    public function getStats(?int $last = null, ?string $fromDate = null, ?string $toDate = null): array
    {
        $query = [];
        if ($last !== null) {
            Validation::requirePositive($last, 'last');
            $query['last'] = (string) $last;
        }
        if ($fromDate !== null) {
            $query['from_date'] = Validation::validateIsoDate($fromDate, 'from_date');
        }
        if ($toDate !== null) {
            $query['to_date'] = Validation::validateIsoDate($toDate, 'to_date');
        }

        $response = $this->transport->get('/account/stats', $query, true);
        return DoodStreamJson::parseAccountStats($response, $this->apiKey, $this->maxErrorSnippetLength);
    }

    /**
     * @return list<DmcaItem>
     */
    public function getDmcaList(?int $perPage = null, ?int $page = null): array
    {
        $query = [];
        if ($perPage !== null) {
            Validation::requirePositive($perPage, 'per_page');
            $query['per_page'] = (string) $perPage;
        }
        if ($page !== null) {
            Validation::requirePositive($page, 'page');
            $query['page'] = (string) $page;
        }

        $response = $this->transport->get('/dmca/list', $query, true);
        return DoodStreamJson::parseDmcaList($response, $this->apiKey, $this->maxErrorSnippetLength);
    }
}
