<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Application;

use DoodStream\Sdk\Domain\ValidationException;

final class Validation
{
    private function __construct() {}

    public static function requireNonEmpty(string $value, string $field): string
    {
        $trimmed = trim($value);
        if ($trimmed === '') {
            throw new ValidationException($field, "{$field} must not be empty.");
        }
        return $trimmed;
    }

    public static function requirePositive(int $value, string $field): void
    {
        if ($value <= 0) {
            throw new ValidationException($field, "{$field} must be greater than 0.");
        }
    }

    public static function requireRange(int $value, int $min, int $max, string $field): void
    {
        if ($value < $min || $value > $max) {
            throw new ValidationException($field, "{$field} must be between {$min} and {$max}.");
        }
    }

    public static function validateIsoDate(string $value, string $field): string
    {
        $trimmed = self::requireNonEmpty($value, $field);
        if (preg_match('/^(\d{4})-(\d{2})-(\d{2})$/', $trimmed, $m) !== 1) {
            throw new ValidationException($field, "{$field} must be in YYYY-MM-DD format.");
        }
        if (!checkdate((int) $m[2], (int) $m[3], (int) $m[1])) {
            throw new ValidationException($field, "{$field} must be a valid calendar date (YYYY-MM-DD).");
        }
        return $trimmed;
    }

    /**
     * Validates created filter: either a valid calendar timestamp "YYYY-MM-DD HH:MM:SS"
     * or a non-negative integer number of minutes ago.
     */
    public static function validateCreatedFilter(string $value): string
    {
        $trimmed = self::requireNonEmpty($value, 'created');
        if (preg_match('/^\d+$/', $trimmed) === 1) {
            return $trimmed;
        }
        if (preg_match('/^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2}):(\d{2})$/', $trimmed, $m) !== 1) {
            throw new ValidationException(
                'created',
                "created must be a valid 'YYYY-MM-DD HH:MM:SS' timestamp or non-negative integer minutes ago.",
            );
        }
        $year = (int) $m[1];
        $month = (int) $m[2];
        $day = (int) $m[3];
        $hour = (int) $m[4];
        $minute = (int) $m[5];
        $second = (int) $m[6];

        if (!checkdate($month, $day, $year) || $hour > 23 || $minute > 59 || $second > 59) {
            throw new ValidationException(
                'created',
                'created must be a valid calendar date and time (YYYY-MM-DD HH:MM:SS).',
            );
        }
        return $trimmed;
    }

    public static function validateHttpUrl(string $value, string $field): string
    {
        $trimmed = self::requireNonEmpty($value, $field);
        if (preg_match('/[\x00-\x1F\x7F]/', $trimmed) === 1) {
            throw new ValidationException($field, "{$field} must be a valid absolute HTTP or HTTPS URL.");
        }
        $parts = parse_url($trimmed);
        if (
            !is_array($parts)
            || !isset($parts['scheme'], $parts['host'])
            || !in_array(strtolower($parts['scheme']), ['http', 'https'], true)
            || $parts['host'] === ''
        ) {
            throw new ValidationException($field, "{$field} must be a valid absolute HTTP or HTTPS URL.");
        }
        return $trimmed;
    }

    /**
     * @param string|list<string> $codes
     */
    public static function validateFileCodes(string|array $codes): string
    {
        if (is_string($codes)) {
            return self::requireNonEmpty($codes, 'file_code');
        }
        if ($codes === []) {
            throw new ValidationException('file_code', 'At least one file code is required.');
        }
        $cleaned = [];
        foreach ($codes as $code) {
            $cleaned[] = self::requireNonEmpty($code, 'file_code');
        }
        return implode(',', $cleaned);
    }
}
