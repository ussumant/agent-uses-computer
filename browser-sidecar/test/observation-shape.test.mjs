import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import fsp from "node:fs/promises";
import http from "node:http";
import os from "node:os";
import path from "node:path";
import {
  assertSafeBrowserAction,
  downloadUrlToFile
} from "../browser-agent.mjs";

test("browser sidecar source exposes production browser actions", () => {
  const source = fs.readFileSync(new URL("../browser-agent.mjs", import.meta.url), "utf8");
  for (const action of ["navigate", "observe", "click", "type", "scroll", "waitFor", "extractLinks", "download", "screenshot", "goBack"]) {
    assert.match(source, new RegExp(`case "${action}"`));
  }
});

test("browser observation includes structured fields consumed by Go", () => {
  const source = fs.readFileSync(new URL("../browser-agent.mjs", import.meta.url), "utf8");
  for (const field of ["url", "title", "text", "links", "buttons", "forms", "downloads", "downloadResults", "screenshotPath", "error", "errorCode"]) {
    assert.match(source, new RegExp(field));
  }
});

test("browser sidecar download results include production hardening metadata", () => {
  const source = fs.readFileSync(new URL("../browser-agent.mjs", import.meta.url), "utf8");
  for (const field of ["status", "contentType", "contentLength", "bytes", "finalUrl", "DOWNLOAD_HTTP_STATUS", "DOWNLOAD_WRONG_CONTENT_TYPE", "DOWNLOAD_TOO_LARGE", "DOWNLOAD_EMPTY", "DOWNLOAD_TRUNCATED", "DOWNLOAD_BLOCKED"]) {
    assert.match(source, new RegExp(field));
  }
});

test("safe browser guard blocks form/login/posting style actions", () => {
  assert.throws(
    () => assertSafeBrowserAction("click", { text: "Submit purchase" }),
    /Blocked unsafe browser click/
  );
  assert.doesNotThrow(() => assertSafeBrowserAction("click", { text: "Download annual report PDF" }));
});

test("URL downloads write valid PDFs and return structured metadata", async () => {
  await withServer(async (baseUrl) => {
    const outputPath = await tempOutputPath("report.pdf");
    const result = await downloadUrlToFile(`${baseUrl}/report.pdf`, outputPath, { outputPath, maxBytes: 1024 });
    assert.equal(result.ok, true);
    assert.equal(result.status, 200);
    assert.equal(result.contentType, "application/pdf");
    assert.equal(result.contentLength, 17);
    assert.equal(result.bytes, 17);
    assert.equal(result.finalUrl, `${baseUrl}/report.pdf`);
    assert.equal(fs.existsSync(outputPath), true);
  });
});

test("URL downloads reject non-200 responses with status metadata", async () => {
  await withServer(async (baseUrl) => {
    const outputPath = await tempOutputPath("missing.pdf");
    const result = await downloadUrlToFile(`${baseUrl}/missing.pdf`, outputPath, { outputPath });
    assert.equal(result.ok, false);
    assert.equal(result.code, "DOWNLOAD_HTTP_STATUS");
    assert.equal(result.status, 404);
    assert.equal(fs.existsSync(outputPath), false);
  });
});

test("PDF-like downloads reject wrong content types before writing", async () => {
  await withServer(async (baseUrl) => {
    const outputPath = await tempOutputPath("wrong.pdf");
    const result = await downloadUrlToFile(`${baseUrl}/html-as-pdf`, outputPath, { outputPath });
    assert.equal(result.ok, false);
    assert.equal(result.code, "DOWNLOAD_WRONG_CONTENT_TYPE");
    assert.equal(result.contentType, "text/html");
    assert.equal(fs.existsSync(outputPath), false);
  });
});

test("downloads reject oversized responses from content-length", async () => {
  await withServer(async (baseUrl) => {
    const outputPath = await tempOutputPath("large.bin");
    const result = await downloadUrlToFile(`${baseUrl}/large.bin`, outputPath, { outputPath, maxBytes: 4 });
    assert.equal(result.ok, false);
    assert.equal(result.code, "DOWNLOAD_TOO_LARGE");
    assert.equal(result.contentLength, 10);
    assert.equal(fs.existsSync(outputPath), false);
  });
});

async function tempOutputPath(filename) {
  const dir = await fsp.mkdtemp(path.join(os.tmpdir(), "auc-browser-sidecar-"));
  return path.join(dir, filename);
}

async function withServer(fn) {
  const pdfBody = Buffer.from("%PDF-1.4\n%test\n%%");
  const server = http.createServer((req, res) => {
    if (req.url === "/report.pdf") {
      res.writeHead(200, {
        "content-type": "application/pdf",
        "content-length": String(pdfBody.length)
      });
      res.end(pdfBody);
      return;
    }
    if (req.url === "/html-as-pdf") {
      const body = "<html>not a pdf</html>";
      res.writeHead(200, {
        "content-type": "text/html",
        "content-length": String(Buffer.byteLength(body))
      });
      res.end(body);
      return;
    }
    if (req.url === "/large.bin") {
      res.writeHead(200, {
        "content-type": "application/octet-stream",
        "content-length": "10"
      });
      res.end("0123456789");
      return;
    }
    res.writeHead(404, { "content-type": "text/plain" });
    res.end("missing");
  });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  const { port } = server.address();
  try {
    await fn(`http://127.0.0.1:${port}`);
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
}
