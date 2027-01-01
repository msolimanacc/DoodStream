<?php

declare(strict_types=1);

use DoodStream\Sdk\Domain\AddRemoteUploadOptions;
use DoodStream\Sdk\Domain\DoodStreamConfig;
use DoodStream\Sdk\DoodStreamClient;

$apiKey = getenv('DOODSTREAM_API_KEY') ?: throw new \RuntimeException('DOODSTREAM_API_KEY is not set.');
$client = new DoodStreamClient(new DoodStreamConfig(apiKey: $apiKey));

$added = $client->remoteUpload()->add(
    'https://example.org/video.mp4',
    new AddRemoteUploadOptions(folderId: '0', newTitle: 'Sample Video'),
);
echo $added->fileCode . PHP_EOL;
