<?php

declare(strict_types=1);

use DoodStream\Sdk\Domain\DoodStreamConfig;
use DoodStream\Sdk\Domain\ListFilesOptions;
use DoodStream\Sdk\DoodStreamClient;

$apiKey = getenv('DOODSTREAM_API_KEY') ?: throw new \RuntimeException('DOODSTREAM_API_KEY is not set.');
$client = new DoodStreamClient(new DoodStreamConfig(apiKey: $apiKey));

$page = $client->files()->list(new ListFilesOptions(page: 1, perPage: 100, folderId: '0'));
var_dump($page);
