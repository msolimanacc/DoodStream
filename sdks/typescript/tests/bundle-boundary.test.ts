import { existsSync, readFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { describe, expect, it } from "vitest";
import { DIST_DIR } from "./test-helpers.js";

function collectReachableFiles(entryFile: string): string[] {
  const visited = new Set<string>();
  const queue = [entryFile];
  const importRegex = /(?:import|export)\s+(?:[^"'`]*?\s+from\s+)?["'](\.[^"']+)["']|import\(["'](\.[^"']+)["']\)/g;

  while (queue.length > 0) {
    const file = queue.shift()!;
    if (visited.has(file)) continue;
    visited.add(file);
    const content = readFileSync(file, "utf8");
    for (const match of content.matchAll(importRegex)) {
      const rel = match[1] ?? match[2];
      if (!rel) continue;
      const target = resolve(dirname(file), rel);
      if (existsSync(target)) {
        queue.push(target);
      }
    }
  }

  return [...visited];
}

describe("bundle boundary — zero node:* imports or Node globals in dist/index.js graph", () => {
  it("contains zero node: imports, require('fs'), or Buffer references in dist/index.js and its imports", () => {
    const entry = resolve(DIST_DIR, "index.js");
    expect(existsSync(entry), "Run `npm run build` before bundle boundary test").toBe(true);

    const files = collectReachableFiles(entry);
    expect(files.length).toBeGreaterThan(1);

    for (const file of files) {
      const content = readFileSync(file, "utf8");
      expect(content, `${file} must not import node:*`).not.toMatch(/["']node:/);
      expect(content, `${file} must not call require("fs")`).not.toMatch(/require\(\s*["'](?:node:)?(?:fs|path|stream)["']\s*\)/);
      expect(content, `${file} must not reference Buffer`).not.toMatch(/\bBuffer\b/);
      expect(content, `${file} must not reference node.js`).not.toMatch(/["']\.\/node\.js["']/);
    }
  });

  it("emits dist/node.js containing uploadFileFromPath", () => {
    const nodeEntry = resolve(DIST_DIR, "node.js");
    expect(existsSync(nodeEntry)).toBe(true);
    expect(readFileSync(nodeEntry, "utf8")).toContain("uploadFileFromPath");
  });
});
