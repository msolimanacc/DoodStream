import { ValidationError } from "../domain/errors.js";

export function requireNonEmpty(value: string, paramName: string): string {
  if (typeof value !== "string" || value.trim().length === 0) {
    throw new ValidationError(`${paramName} is required and cannot be empty or whitespace.`);
  }
  return value;
}

export function requirePositiveInt(value: number, paramName: string): number {
  if (!Number.isInteger(value) || value <= 0) {
    throw new ValidationError(`${paramName} must be a positive integer.`);
  }
  return value;
}

export function requireHttpUrl(value: string, paramName: string): string {
  if (typeof value !== "string" || value.trim().length === 0) {
    throw new ValidationError(`${paramName} must be a valid absolute HTTP or HTTPS URL.`);
  }
  let parsed: URL;
  try {
    parsed = new URL(value.trim());
  } catch {
    throw new ValidationError(`${paramName} must be a valid absolute HTTP or HTTPS URL.`);
  }
  if (parsed.protocol !== "http:" && parsed.protocol !== "https:") {
    throw new ValidationError(`${paramName} must be a valid absolute HTTP or HTTPS URL.`);
  }
  return value;
}

export function requireIsoDate(value: string, paramName: string): string {
  if (typeof value !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(value)) {
    throw new ValidationError(`${paramName} must be formatted strictly as YYYY-MM-DD.`);
  }
  const [yearStr, monthStr, dayStr] = value.split("-");
  const year = Number.parseInt(yearStr!, 10);
  const month = Number.parseInt(monthStr!, 10);
  const day = Number.parseInt(dayStr!, 10);
  const dt = new Date(Date.UTC(year, month - 1, day));
  if (
    dt.getUTCFullYear() !== year ||
    dt.getUTCMonth() !== month - 1 ||
    dt.getUTCDate() !== day
  ) {
    throw new ValidationError(`${paramName} must be a valid calendar date formatted as YYYY-MM-DD.`);
  }
  return value;
}

export function joinAndValidateFileCodes(fileCodes: string | readonly string[]): string {
  const list = typeof fileCodes === "string" ? [fileCodes] : fileCodes;
  if (!Array.isArray(list) || list.length === 0) {
    throw new ValidationError("At least one fileCode is required.");
  }
  const validated: string[] = [];
  for (const code of list) {
    validated.push(requireNonEmpty(code, "fileCode"));
  }
  return validated.join(",");
}
