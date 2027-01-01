<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Infrastructure;

use Psr\Http\Message\StreamInterface;

/**
 * Non-closing PSR-7 stream wrapper used for replayable upload attempts so
 * AppendStream::close() after an attempt does not close the caller's stream or resource.
 */
final class NonClosingStream implements StreamInterface
{
    public function __construct(
        private readonly StreamInterface $inner,
    ) {}

    public function __toString(): string
    {
        return (string) $this->inner;
    }

    public function close(): void
    {
        // Intentionally a no-op; caller or uploadFileFromPath() owns stream lifetime.
    }

    public function detach()
    {
        // Prevent callers from detaching and closing the underlying resource.
        return null;
    }

    public function getSize(): ?int
    {
        return $this->inner->getSize();
    }

    public function tell(): int
    {
        return $this->inner->tell();
    }

    public function eof(): bool
    {
        return $this->inner->eof();
    }

    public function isSeekable(): bool
    {
        return $this->inner->isSeekable();
    }

    public function seek(int $offset, int $whence = SEEK_SET): void
    {
        $this->inner->seek($offset, $whence);
    }

    public function rewind(): void
    {
        $this->inner->rewind();
    }

    public function isWritable(): bool
    {
        return $this->inner->isWritable();
    }

    public function write(string $string): int
    {
        return $this->inner->write($string);
    }

    public function isReadable(): bool
    {
        return $this->inner->isReadable();
    }

    public function read(int $length): string
    {
        return $this->inner->read($length);
    }

    public function getContents(): string
    {
        return $this->inner->getContents();
    }

    public function getMetadata(?string $key = null)
    {
        return $this->inner->getMetadata($key);
    }
}
