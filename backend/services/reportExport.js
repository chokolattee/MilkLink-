// Phase 10: report documents (CSV, Excel, PDF) and short-lived download links.
const fs = require('fs');
const jwt = require('jsonwebtoken');
const PDFDocument = require('pdfkit');
const env = require('../config/env');
const { logoPath } = require('../config/contracts');
const ApiError = require('../utils/ApiError');
const { toCsv, displayValue, safeText, exportFileName } = require('../utils/reportRules');

const ISSUER = 'milklink';
const EXPORT_AUDIENCE = 'milklink-report-export';
const LINK_TTL_SECONDS = 120;
const FORMATS = {
  csv: 'text/csv; charset=utf-8',
  xlsx: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  pdf: 'application/pdf',
};

/**
 * A browser or phone opens the export URL directly, so it cannot send the
 * Authorization header. The app gets a link carrying a signed token instead.
 * The token is bound to the user, their tokenVersion, the report and the
 * filters, and lasts LINK_TTL_SECONDS. Its audience differs from API access
 * tokens, so it cannot be used to call anything else.
 */
function signExportToken(user, key, format, filters, purpose = 'export') {
  return jwt.sign({ sub: String(user._id), tv: user.tokenVersion, key, format, filters, purpose }, env.jwt.accessSecret, {
    expiresIn: LINK_TTL_SECONDS,
    issuer: ISSUER,
    audience: EXPORT_AUDIENCE,
    algorithm: 'HS256',
  });
}

function verifyExportToken(token) {
  try {
    return jwt.verify(token, env.jwt.accessSecret, { issuer: ISSUER, audience: EXPORT_AUDIENCE, algorithms: ['HS256'] });
  } catch {
    throw ApiError.unauthenticated('This download link has expired. Export the report again.');
  }
}

// ---------- opaque, single-use download codes ----------
// A JWT in the URL can be decoded by anyone who sees it (browser history,
// proxy logs, a copied link): it carried the account _id and report filters.
// The link now carries only a random code; the signed token stays on the
// server, keyed by that code, and is removed on first use or after
// LINK_TTL_SECONDS. Note: held in this process's memory, so with several API
// instances the download must reach the instance that issued it (sticky
// sessions) or this map must move to a shared store such as Redis.
const crypto = require('crypto');
const pendingDownloads = new Map();

function sweepDownloads(now = Date.now()) {
  for (const [code, entry] of pendingDownloads) if (entry.expires <= now) pendingDownloads.delete(code);
}

/** Returns an opaque code (256 random bits) for a fresh export token. */
function issueDownloadCode(user, key, format, filters, purpose = 'export') {
  sweepDownloads();
  const code = crypto.randomBytes(32).toString('base64url');
  pendingDownloads.set(code, { token: signExportToken(user, key, format, filters, purpose), expires: Date.now() + LINK_TTL_SECONDS * 1000 });
  return code;
}

/** Exchanges a code for its verified payload, once. */
function redeemDownloadCode(code) {
  sweepDownloads();
  const entry = typeof code === 'string' ? pendingDownloads.get(code) : null;
  if (!entry) throw ApiError.unauthenticated('This download link has expired or was already used. Export the report again.');
  pendingDownloads.delete(code);
  return verifyExportToken(entry.token);
}

let excelJs;
function loadExcel() {
  if (excelJs === undefined) {
    try {
      // eslint-disable-next-line global-require
      excelJs = require('exceljs');
    } catch {
      excelJs = null;
    }
  }
  return excelJs;
}

function headerLines(report) {
  const range = `${displayValue(report.range.from, 'date')} to ${displayValue(report.range.to, 'date')}`;
  const filters = Object.entries(report.filters || {})
    .map(([k, v]) => `${k}: ${v}`)
    .join(', ');
  return [
    `Pasig City Human Milk Bank - ${report.title}`,
    `Period: ${range} (Asia/Manila)`,
    filters ? `Filters: ${filters}` : null,
    `Generated: ${displayValue(report.generatedAt, 'datetime')}`,
    report.truncated ? 'Only the first rows are included. Narrow the filters for a complete report.' : null,
  ].filter(Boolean);
}

async function toXlsx(report) {
  const ExcelJS = loadExcel();
  if (!ExcelJS) throw new ApiError(501, 'NOT_CONFIGURED', 'Excel export is not available on this server. Use CSV instead.');
  const wb = new ExcelJS.Workbook();
  wb.creator = 'MilkLink';
  wb.created = new Date();
  const ws = wb.addWorksheet(report.key.slice(0, 31));
  for (const line of headerLines(report)) ws.addRow([line]);
  ws.getRow(1).font = { bold: true, size: 13 };
  ws.addRow([]);
  const head = ws.addRow(report.columns.map((c) => c.label));
  head.font = { bold: true };
  head.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFDCE8F7' } };
  for (const row of report.rows) {
    ws.addRow(
      report.columns.map((c) => {
        const v = displayValue(row[c.key], c.type);
        return typeof v === 'number' ? v : safeText(v);
      })
    );
  }
  ws.addRow([]);
  for (const s of report.summary || []) ws.addRow([s.label, s.value]);
  report.columns.forEach((c, i) => {
    ws.getColumn(i + 1).width = Math.min(40, Math.max(10, c.label.length + 4));
  });
  return Buffer.from(await wb.xlsx.writeBuffer());
}

function toPdf(report) {
  return new Promise((resolve, reject) => {
    const landscape = report.columns.length > 6;
    const doc = new PDFDocument({ size: 'A4', layout: landscape ? 'landscape' : 'portrait', margin: 36, bufferPages: true });
    const chunks = [];
    doc.on('data', (c) => chunks.push(c));
    doc.on('end', () => resolve(Buffer.concat(chunks)));
    doc.on('error', reject);
    try {
      const left = doc.page.margins.left;
      const width = doc.page.width - left - doc.page.margins.right;
      if (fs.existsSync(logoPath)) doc.image(logoPath, left, doc.y, { fit: [44, 44] });
      const [title, ...rest] = headerLines(report);
      doc.font('Helvetica-Bold').fontSize(13).fillColor('#0A1F44').text(title, left + 54, doc.y + 4);
      doc.font('Helvetica').fontSize(8.5).fillColor('#3C4555');
      for (const line of rest) doc.text(line, left + 54);
      doc.x = left;
      doc.moveDown(1);

      const summary = (report.summary || []).map((s) => `${s.label}: ${s.value}`).join('   |   ');
      if (summary) doc.font('Helvetica-Bold').fontSize(9).fillColor('#1D4ED8').text(summary, left, doc.y, { width }).moveDown(0.6);

      const colW = width / report.columns.length;
      const drawRow = (cells, bold) => {
        doc.font(bold ? 'Helvetica-Bold' : 'Helvetica').fontSize(7.5);
        const h = Math.max(...cells.map((t) => doc.heightOfString(t, { width: colW - 4 }))) + 4;
        if (doc.y + h > doc.page.height - doc.page.margins.bottom - 20) {
          doc.addPage();
          if (!bold) drawRow(report.columns.map((c) => c.label), true);
        }
        const y = doc.y;
        if (bold) doc.rect(left, y, width, h).fill('#DCE8F7');
        doc.fillColor('#1F2937');
        cells.forEach((t, i) => doc.text(t, left + i * colW + 2, y + 2, { width: colW - 4 }));
        doc.y = y + h;
        doc.moveTo(left, doc.y).lineTo(left + width, doc.y).lineWidth(0.3).strokeColor('#C9D6EA').stroke();
      };
      drawRow(report.columns.map((c) => c.label), true);
      for (const row of report.rows) drawRow(report.columns.map((c) => String(displayValue(row[c.key], c.type))), false);
      if (report.rows.length === 0) doc.font('Helvetica-Oblique').fontSize(9).text('No records in this period.', left, doc.y + 6);

      const range = doc.bufferedPageRange();
      for (let i = range.start; i < range.start + range.count; i += 1) {
        doc.switchToPage(i);
        const bottom = doc.page.margins.bottom;
        doc.page.margins.bottom = 0;
        doc
          .font('Helvetica')
          .fontSize(7.5)
          .fillColor('#6B7280')
          .text(`Confidential - RA 10173 Data Privacy Act  |  Page ${i + 1} of ${range.count}`, left, doc.page.height - 24, {
            width,
            align: 'center',
            lineBreak: false,
          });
        doc.page.margins.bottom = bottom;
      }
      doc.end();
    } catch (err) {
      reject(err);
    }
  });
}

async function render(report, format) {
  if (!FORMATS[format]) throw ApiError.badRequest('Format must be csv, xlsx or pdf');
  let body;
  if (format === 'csv') body = Buffer.from(toCsv(report.columns, report.rows), 'utf8');
  else if (format === 'xlsx') body = await toXlsx(report);
  else body = await toPdf(report);
  return { body, contentType: FORMATS[format], fileName: exportFileName(report.key, report.range, format) };
}

module.exports = { signExportToken, verifyExportToken, issueDownloadCode, redeemDownloadCode, render, excelAvailable: () => Boolean(loadExcel()), FORMATS, LINK_TTL_SECONDS };
