import fs from "node:fs/promises";
import path from "node:path";
import { pathToFileURL } from "node:url";

const statePath = path.join(process.env.HOME || ".", ".auc-browser-sidecar-state.json");
const DEFAULT_MAX_DOWNLOAD_BYTES = 50 * 1024 * 1024;
const DOWNLOAD_TIMEOUT_MS = 45000;
const SAFE_ACTION_BLOCKLIST = [
  /log\s*in/i,
  /sign\s*in/i,
  /submit/i,
  /send/i,
  /post/i,
  /purchase/i,
  /buy/i,
  /checkout/i,
  /pay/i,
  /account\s+settings/i,
  /message/i
];

async function main() {
  const input = await readJSONStdin();
  const action = input.action || "";
  const args = input.args || {};
  const state = await loadState();

  const { chromium } = await import("playwright");
  const browser = await chromium.launch({ headless: true });
  const context = await browser.newContext({
    acceptDownloads: true,
    viewport: { width: 1280, height: 900 },
    userAgent: "AgentUsesComputer/0.1 Playwright"
  });
  const page = await context.newPage();

  try {
    if (state.url && !["navigate", "search"].includes(action)) {
      await page.goto(state.url, { waitUntil: "domcontentloaded", timeout: 30000 }).catch(() => {});
    }

    let observation;
    switch (action) {
      case "navigate":
      case "open":
        await goto(page, required(args.url, "url"));
        observation = await observe(page, action);
        break;
      case "search":
        await goto(page, `https://duckduckgo.com/?q=${encodeURIComponent(required(args.query, "query"))}`);
        observation = await observe(page, action);
        break;
      case "observe":
        if (args.url) await goto(page, args.url);
        observation = await observe(page, action);
        break;
      case "click":
        assertSafeBrowserAction("click", args);
        await clickTarget(page, args);
        observation = await observe(page, action);
        break;
      case "type":
        assertSafeBrowserAction("type", args);
        await typeTarget(page, args);
        observation = await observe(page, action);
        break;
      case "scroll":
        await scroll(page, args);
        observation = await observe(page, action);
        break;
      case "waitFor":
        await waitFor(page, args);
        observation = await observe(page, action);
        break;
      case "extractLinks":
        if (args.url && !isPreviousReference(args.url)) await goto(page, args.url);
        observation = await observe(page, action);
        observation.links = filterLinks(observation.links, args.filter || "");
        break;
      case "download":
        observation = await download(page, args);
        break;
      case "screenshot":
        if (args.url) await goto(page, args.url);
        if (args.waitSeconds) await page.waitForTimeout(Number(args.waitSeconds) * 1000);
        observation = await observe(page, action);
        observation.screenshotPath = await screenshot(page, args.outputPath, input.outputRoot);
        break;
      case "goBack":
        await page.goBack({ waitUntil: "domcontentloaded", timeout: 15000 }).catch(() => {});
        observation = await observe(page, action);
        break;
      default:
        throw new Error(`Unsupported browser action: ${action}`);
    }

    await saveState({ url: observation.url || page.url() });
    console.log(JSON.stringify(observation));
  } finally {
    await browser.close();
  }
}

async function readJSONStdin() {
  const chunks = [];
  for await (const chunk of process.stdin) chunks.push(chunk);
  const text = Buffer.concat(chunks).toString("utf8").trim();
  return text ? JSON.parse(text) : {};
}

async function loadState() {
  try {
    return JSON.parse(await fs.readFile(statePath, "utf8"));
  } catch {
    return {};
  }
}

async function saveState(state) {
  await fs.writeFile(statePath, JSON.stringify(state), "utf8").catch(() => {});
}

async function goto(page, url) {
  await page.goto(url, { waitUntil: "domcontentloaded", timeout: 45000 });
  await page.waitForLoadState("networkidle", { timeout: 8000 }).catch(() => {});
}

async function observe(page, action) {
  const data = await page.evaluate(() => {
    const visible = (el) => {
      const style = window.getComputedStyle(el);
      const rect = el.getBoundingClientRect();
      return style.visibility !== "hidden" && style.display !== "none" && rect.width > 0 && rect.height > 0;
    };
    const clean = (text) => (text || "").replace(/\s+/g, " ").trim();
    const links = Array.from(document.querySelectorAll("a[href]"))
      .filter(visible)
      .slice(0, 80)
      .map((a) => ({ text: clean(a.innerText || a.getAttribute("aria-label") || a.href), url: new URL(a.href, location.href).href }));
    const buttons = Array.from(document.querySelectorAll("button, input[type=button], input[type=submit], [role=button]"))
      .filter(visible)
      .slice(0, 40)
      .map((el) => clean(el.innerText || el.value || el.getAttribute("aria-label")));
    const forms = Array.from(document.querySelectorAll("form"))
      .filter(visible)
      .slice(0, 20)
      .map((form) => clean(form.innerText || form.getAttribute("aria-label")));
    return {
      title: document.title || "",
      text: clean(document.body ? document.body.innerText : "").slice(0, 4000),
      links,
      buttons: buttons.filter(Boolean),
      forms: forms.filter(Boolean)
    };
  });
  return {
    action,
    url: page.url(),
    title: data.title,
    text: data.text,
    links: data.links,
    buttons: data.buttons,
    forms: data.forms,
    downloads: [],
    downloadResults: [],
    screenshotPath: "",
    error: "",
    errorCode: ""
  };
}

async function clickTarget(page, args) {
  if (args.url) await goto(page, args.url);
  if (args.selector) {
    await page.locator(args.selector).first().click({ timeout: 15000 });
    return;
  }
  const text = required(args.text, "text");
  await page.getByText(text, { exact: false }).first().click({ timeout: 15000 });
}

async function typeTarget(page, args) {
  if (args.url) await goto(page, args.url);
  await page.locator(required(args.selector, "selector")).first().fill(required(args.text, "text"), { timeout: 15000 });
}

async function scroll(page, args) {
  const direction = (args.direction || "down").toLowerCase();
  const amount = Number(args.amount || 700);
  await page.mouse.wheel(0, direction === "up" ? -amount : amount);
  await page.waitForTimeout(400);
}

async function waitFor(page, args) {
  if (args.selector) {
    await page.locator(args.selector).first().waitFor({ timeout: Number(args.waitSeconds || 5) * 1000 });
  } else if (args.text) {
    await page.getByText(args.text, { exact: false }).first().waitFor({ timeout: Number(args.waitSeconds || 5) * 1000 });
  } else {
    await page.waitForTimeout(Number(args.waitSeconds || 3) * 1000);
  }
}

async function download(page, args) {
  const outputPath = required(args.outputPath, "outputPath");
  if (args.url && !isPreviousReference(args.url) && !(args.selector || args.text)) {
    return await downloadUrl(page, args, outputPath);
  }

  if (args.url && !isPreviousReference(args.url)) await goto(page, args.url);
  if (args.selector || args.text) {
    const target = args.selector ? page.locator(args.selector).first() : page.getByText(args.text, { exact: false }).first();
    const result = await downloadFromClick(page, target, args, outputPath);
    return await observationForDownload(page, result);
  } else {
    throw new Error("browser.download requires url or selector/text");
  }
}

async function downloadUrl(page, args, outputPath) {
  const result = await downloadUrlToFile(args.url, outputPath, args);
  return await observationForDownload(page, result);
}

async function observationForDownload(page, result) {
  const observation = await observe(page, "download").catch(() => ({
    action: "download",
    url: result.finalUrl || result.url || "",
    title: "",
    text: "",
    links: [],
    buttons: [],
    forms: [],
    downloads: [],
    downloadResults: [],
    screenshotPath: "",
    error: "",
    errorCode: ""
  }));
  observation.url = result.finalUrl || observation.url || result.url || "";
  observation.downloadResults = [result];
  if (result.ok) {
    observation.downloads = [result.path];
  } else {
    observation.downloads = [];
    observation.error = result.error;
    observation.errorCode = result.code;
  }
  return observation;
}

async function downloadUrlToFile(url, outputPath, args = {}) {
  const maxBytes = maxDownloadBytes(args);
  const result = makeDownloadResult({ url, finalUrl: url, path: outputPath });
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), Number(args.timeoutMs || DOWNLOAD_TIMEOUT_MS));
  let tempPath = `${outputPath}.part`;

  try {
    const response = await fetch(url, {
      redirect: "follow",
      signal: controller.signal,
      headers: { "user-agent": "AgentUsesComputer/0.1 Playwright" }
    });
    result.finalUrl = response.url || url;
    result.status = response.status;
    result.contentType = headerValue(response.headers, "content-type");
    result.contentLength = parseContentLength(headerValue(response.headers, "content-length"));
    result.contentDisposition = headerValue(response.headers, "content-disposition");

    const validationError = validateDownloadHeaders(result, args, maxBytes);
    if (validationError) return failDownloadResult(result, validationError.code, validationError.error);

    await fs.mkdir(path.dirname(outputPath), { recursive: true });
    const file = await fs.open(tempPath, "w");
    try {
      if (!response.body) return failDownloadResult(result, "DOWNLOAD_BLOCKED", "Response did not expose a downloadable body");
      for await (const chunk of response.body) {
        result.bytes += chunk.byteLength;
        if (result.bytes > maxBytes) {
          await file.close();
          await fs.rm(tempPath, { force: true }).catch(() => {});
          return failDownloadResult(result, "DOWNLOAD_TOO_LARGE", `Download exceeded ${maxBytes} bytes`);
        }
        await file.write(chunk);
      }
    } finally {
      await file.close().catch(() => {});
    }

    const bodyError = validateDownloadedBody(result);
    if (bodyError) {
      await fs.rm(tempPath, { force: true }).catch(() => {});
      return failDownloadResult(result, bodyError.code, bodyError.error);
    }
    const pdfBodyError = await validatePdfLikeBody(tempPath, result, args);
    if (pdfBodyError) {
      await fs.rm(tempPath, { force: true }).catch(() => {});
      return failDownloadResult(result, pdfBodyError.code, pdfBodyError.error);
    }

    await fs.rename(tempPath, outputPath);
    result.ok = true;
    return result;
  } catch (error) {
    await fs.rm(tempPath, { force: true }).catch(() => {});
    const code = result.contentLength !== null && result.bytes > 0 && result.bytes !== result.contentLength
      ? "DOWNLOAD_TRUNCATED"
      : error.name === "AbortError" ? "DOWNLOAD_BLOCKED" : "DOWNLOAD_FAILED";
    return failDownloadResult(result, code, error.message || "Download failed");
  } finally {
    clearTimeout(timeout);
  }
}

async function downloadFromClick(page, target, args, outputPath) {
  let response = null;
  const onResponse = (candidate) => {
    if (!response && isLikelyDownloadResponse(candidate)) response = candidate;
  };
  page.on("response", onResponse);
  try {
    const [download] = await Promise.all([
      page.waitForEvent("download", { timeout: 30000 }),
      target.click()
    ]);
    const result = makeDownloadResult({ url: download.url(), finalUrl: download.url(), path: outputPath });
    if (response) {
      result.finalUrl = response.url();
      result.status = response.status();
      const headers = response.headers();
      result.contentType = headers["content-type"] || "";
      result.contentLength = parseContentLength(headers["content-length"] || "");
      result.contentDisposition = headers["content-disposition"] || "";
    }

    const validationError = validateDownloadHeaders(result, args, maxDownloadBytes(args), download.suggestedFilename());
    if (validationError) return failDownloadResult(result, validationError.code, validationError.error);

    await fs.mkdir(path.dirname(outputPath), { recursive: true });
    await download.saveAs(outputPath);
    const failure = await download.failure();
    if (failure) return failDownloadResult(result, "DOWNLOAD_FAILED", failure);
    const stats = await fs.stat(outputPath);
    result.bytes = stats.size;
    const bodyError = validateDownloadedBody(result);
    if (bodyError) {
      await fs.rm(outputPath, { force: true }).catch(() => {});
      return failDownloadResult(result, bodyError.code, bodyError.error);
    }
    const pdfBodyError = await validatePdfLikeBody(outputPath, result, args, download.suggestedFilename());
    if (pdfBodyError) {
      await fs.rm(outputPath, { force: true }).catch(() => {});
      return failDownloadResult(result, pdfBodyError.code, pdfBodyError.error);
    }
    result.ok = true;
    return result;
  } catch (error) {
    return failDownloadResult(makeDownloadResult({ url: page.url(), finalUrl: page.url(), path: outputPath }), "DOWNLOAD_BLOCKED", `No browser download was produced: ${error.message}`);
  } finally {
    page.off("response", onResponse);
  }
}

function isLikelyDownloadResponse(response) {
  const headers = response.headers();
  const disposition = headers["content-disposition"] || "";
  const type = headers["content-type"] || "";
  return /attachment/i.test(disposition) || /pdf|octet-stream|zip|csv|excel|msword|officedocument|image\//i.test(type);
}

function makeDownloadResult(fields) {
  return {
    ok: false,
    code: "",
    error: "",
    path: fields.path || "",
    url: fields.url || "",
    finalUrl: fields.finalUrl || fields.url || "",
    status: 0,
    contentType: "",
    contentLength: null,
    contentDisposition: "",
    bytes: 0
  };
}

function validateDownloadHeaders(result, args, maxBytes, suggestedFilename = "") {
  if (result.status && result.status !== 200) {
    return { code: "DOWNLOAD_HTTP_STATUS", error: `Download returned HTTP ${result.status}` };
  }
  if (result.contentLength !== null && result.contentLength > maxBytes) {
    return { code: "DOWNLOAD_TOO_LARGE", error: `Download content-length ${result.contentLength} exceeds ${maxBytes} bytes` };
  }
  if (expectsPdfDownload(args, result, suggestedFilename) && result.contentType && !isPdfContentType(result.contentType)) {
    return { code: "DOWNLOAD_WRONG_CONTENT_TYPE", error: `Expected a PDF download but received content-type "${result.contentType || "unknown"}"` };
  }
  if (!expectsPdfDownload(args, result, suggestedFilename) && isLikelyHtmlPage(result)) {
    return { code: "DOWNLOAD_BLOCKED", error: `Resource looks like an HTML page, not a downloadable file (${result.contentType || "unknown"})` };
  }
  return null;
}

function validateDownloadedBody(result) {
  if (result.bytes <= 0) return { code: "DOWNLOAD_EMPTY", error: "Downloaded file is empty" };
  if (result.contentLength !== null && result.bytes !== result.contentLength) {
    return { code: "DOWNLOAD_TRUNCATED", error: `Downloaded ${result.bytes} bytes but expected ${result.contentLength}` };
  }
  return null;
}

async function validatePdfLikeBody(filePath, result, args, suggestedFilename = "") {
  if (!expectsPdfDownload(args, result, suggestedFilename)) return null;
  if (isStrictPdfContentType(result.contentType)) return null;
  if (await fileStartsWithPdf(filePath)) return null;
  const received = result.contentType || "unknown";
  return { code: "DOWNLOAD_WRONG_CONTENT_TYPE", error: `Expected a PDF download but received content-type "${received}" and non-PDF bytes` };
}

function failDownloadResult(result, code, error) {
  result.ok = false;
  result.code = code;
  result.error = error;
  return result;
}

function headerValue(headers, name) {
  return headers.get(name) || "";
}

function parseContentLength(value) {
  if (!value) return null;
  const parsed = Number(value);
  return Number.isFinite(parsed) && parsed >= 0 ? parsed : null;
}

function maxDownloadBytes(args) {
  const value = Number(args.maxBytes || process.env.AUC_BROWSER_MAX_DOWNLOAD_BYTES || DEFAULT_MAX_DOWNLOAD_BYTES);
  return Number.isFinite(value) && value > 0 ? value : DEFAULT_MAX_DOWNLOAD_BYTES;
}

function expectsPdfDownload(args, result, suggestedFilename = "") {
  const expected = String(args.expectedContentType || args.contentType || args.fileType || "").toLowerCase();
  const haystack = `${args.url || ""} ${args.outputPath || ""} ${result.url || ""} ${result.finalUrl || ""} ${suggestedFilename}`.toLowerCase();
  return expected.includes("pdf") || /\.pdf($|[?#\s])/i.test(haystack) || haystack.includes("/pdf/");
}

function isPdfContentType(contentType) {
  const normalized = String(contentType || "").split(";")[0].trim().toLowerCase();
  return ["application/pdf", "application/x-pdf", "application/octet-stream", "binary/octet-stream"].includes(normalized);
}

function isStrictPdfContentType(contentType) {
  const normalized = String(contentType || "").split(";")[0].trim().toLowerCase();
  return normalized === "application/pdf" || normalized === "application/x-pdf";
}

async function fileStartsWithPdf(filePath) {
  const file = await fs.open(filePath, "r");
  try {
    const buffer = Buffer.alloc(5);
    const { bytesRead } = await file.read(buffer, 0, 5, 0);
    return bytesRead === 5 && buffer.toString("ascii") === "%PDF-";
  } finally {
    await file.close();
  }
}

function isLikelyHtmlPage(result) {
  const normalized = String(result.contentType || "").split(";")[0].trim().toLowerCase();
  return normalized === "text/html" && !/attachment/i.test(result.contentDisposition || "");
}

async function screenshot(page, outputPath, outputRoot) {
  const resolved = outputPath || path.join(outputRoot || process.cwd(), `browser-screenshot-${Date.now()}.png`);
  await fs.mkdir(path.dirname(resolved), { recursive: true });
  await page.screenshot({ path: resolved, fullPage: true });
  return resolved;
}

function filterLinks(links, hint) {
  const lower = String(hint || "").toLowerCase();
  if (!lower) return links;
  const filtered = links.filter((link) => {
    const haystack = `${link.text || ""} ${link.url || ""}`.toLowerCase();
    return lower.split(/\s+/).filter(Boolean).some((token) => haystack.includes(token)) || haystack.includes(".pdf") || haystack.includes("/pdf/");
  });
  return filtered.length ? filtered : links;
}

function isPreviousReference(value) {
  return /previous|prior|search result|extracted link|best result/i.test(String(value || ""));
}

function assertSafeBrowserAction(action, args) {
  const haystack = `${args.selector || ""} ${args.text || ""} ${args.url || ""}`.trim();
  if (SAFE_ACTION_BLOCKLIST.some((pattern) => pattern.test(haystack))) {
    const error = new Error(`Blocked unsafe browser ${action}: ${haystack}`);
    error.code = "BLOCKED_UNSAFE_ACTION";
    throw error;
  }
}

function required(value, name) {
  if (value === undefined || value === null || String(value).trim() === "") {
    throw new Error(`${name} is required`);
  }
  return String(value);
}

if (import.meta.url === pathToFileURL(process.argv[1] || "").href) {
  main().catch((error) => {
    console.log(JSON.stringify({ action: "", url: "", title: "", text: "", links: [], buttons: [], forms: [], downloads: [], downloadResults: [], screenshotPath: "", error: error.message, errorCode: error.code || "BROWSER_ACTION_FAILED" }));
    process.exitCode = 1;
  });
}

export {
  assertSafeBrowserAction,
  downloadUrlToFile,
  expectsPdfDownload,
  isPdfContentType,
  validateDownloadHeaders,
  validateDownloadedBody
};
