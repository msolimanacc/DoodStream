<?php

declare(strict_types=1);

use DoodStream\Sdk\Domain\DoodStreamConfig;
use DoodStream\Sdk\DoodStreamClient;

$apiKey = getenv('DOODSTREAM_API_KEY') ?: throw new \RuntimeException('DOODSTREAM_API_KEY is not set.');
$client = new DoodStreamClient(new DoodStreamConfig(apiKey: $apiKey));

$statuses = $client->remoteUpload()->getStatus('FILE_CODE');
var_dump($statuses);
