// Renders a signed application into a multi-page A4 PDF buffer.
const fs = require('fs');
const PDFDocument = require('pdfkit');
const { logoPath } = require('../../config/contracts');

const COLORS = { primary: '#1D4ED8', heading: '#0A1F44', text: '#334155', muted: '#64748B', line: '#CBD5E1' };
const MARGIN = 50;

function formatManila(date) {
  return new Date(date).toLocaleString('en-PH', { timeZone: 'Asia/Manila', dateStyle: 'long', timeStyle: 'short' });
}

function ensureSpace(doc, height) {
  if (doc.y + height > doc.page.height - doc.page.margins.bottom) doc.addPage();
}

function sectionHeading(doc, title) {
  ensureSpace(doc, 50);
  doc.moveDown(0.8);
  doc.font('Helvetica-Bold').fontSize(13).fillColor(COLORS.primary).text(title);
  const y = doc.y + 2;
  doc.moveTo(MARGIN, y).lineTo(doc.page.width - MARGIN, y).lineWidth(0.8).strokeColor(COLORS.line).stroke();
  doc.moveDown(0.5);
}

function fieldRow(doc, label, value) {
  ensureSpace(doc, 30);
  doc.font('Helvetica-Bold').fontSize(9.5).fillColor(COLORS.heading).text(label);
  doc.font('Helvetica').fontSize(10).fillColor(COLORS.text).text(value == null || value === '' ? '-' : String(value));
  doc.moveDown(0.35);
}

function questionRow(doc, en, tl, answer) {
  ensureSpace(doc, 45);
  doc.font('Helvetica-Bold').fontSize(9.5).fillColor(COLORS.heading).text(en);
  if (tl) doc.font('Helvetica-Oblique').fontSize(9).fillColor(COLORS.muted).text(tl);
  doc.font('Helvetica').fontSize(10).fillColor(COLORS.text).text(`Answer / Sagot: ${answer}`);
  doc.moveDown(0.45);
}

/**
 * model: {
 *   applicationType, referenceNumber, submittedAt, consentVersion, termsVersion,
 *   sections: [{ title, rows?: [{label, value}], questions?: [{en, tl, answer}] }],
 *   consent: { statements: [{ en, tl, accepted }], printedName },
 *   signaturePng: Buffer
 * }
 */
function buildApplicationPdf(model) {
  return new Promise((resolve, reject) => {
    const doc = new PDFDocument({
      size: 'A4',
      margin: MARGIN,
      bufferPages: true,
      info: { Title: `MilkLink ${model.applicationType} Application ${model.referenceNumber}`, Author: 'Pasig City Human Milk Bank' },
    });
    const chunks = [];
    doc.on('data', (c) => chunks.push(c));
    doc.on('end', () => resolve(Buffer.concat(chunks)));
    doc.on('error', reject);

    try {
      // Header
      const top = doc.y;
      if (fs.existsSync(logoPath)) doc.image(logoPath, MARGIN, top, { fit: [70, 70] });
      doc
        .font('Helvetica-Bold')
        .fontSize(16)
        .fillColor(COLORS.heading)
        .text('Pasig City Human Milk Bank', MARGIN + 85, top + 5);
      doc.font('Helvetica').fontSize(12).fillColor(COLORS.primary).text(`MilkLink ${model.applicationType} Application`, MARGIN + 85);
      doc.font('Helvetica').fontSize(9).fillColor(COLORS.text);
      doc.text(`Reference No.: ${model.referenceNumber}`, MARGIN + 85);
      doc.text(`Submitted: ${formatManila(model.submittedAt)} (Asia/Manila)`, MARGIN + 85);
      doc.text(`Consent version: ${model.consentVersion}   Terms version: ${model.termsVersion}`, MARGIN + 85);
      doc.x = MARGIN;
      doc.y = Math.max(doc.y, top + 75);

      for (const section of model.sections) {
        sectionHeading(doc, section.title);
        for (const row of section.rows || []) fieldRow(doc, row.label, row.value);
        for (const q of section.questions || []) questionRow(doc, q.en, q.tl, q.answer);
      }

      sectionHeading(doc, 'Consent & Confirmation / Pahintulot at Kumpirmasyon');
      for (const s of model.consent.statements) {
        ensureSpace(doc, 60);
        doc.font('Helvetica-Bold').fontSize(9.5).fillColor(COLORS.heading).text(`[${s.accepted ? 'X' : ' '}] ${s.en}`);
        doc.font('Helvetica-Oblique').fontSize(9).fillColor(COLORS.muted).text(s.tl, { indent: 18 });
        doc.moveDown(0.45);
      }

      ensureSpace(doc, 170);
      doc.moveDown(0.5);
      fieldRow(doc, 'Full Name (Printed Confirmation)', model.consent.printedName);
      doc.font('Helvetica-Bold').fontSize(9.5).fillColor(COLORS.heading).text('E-Signature');
      const sigY = doc.y + 4;
      doc.image(model.signaturePng, MARGIN, sigY, { fit: [240, 90] });
      doc.y = sigY + 94;
      doc.moveTo(MARGIN, doc.y).lineTo(MARGIN + 240, doc.y).lineWidth(0.6).strokeColor(COLORS.text).stroke();
      doc.moveDown(0.3);
      doc.font('Helvetica').fontSize(9).fillColor(COLORS.text).text(`Signed electronically on ${formatManila(model.submittedAt)}`);

      // Footer on every page. Bottom margin is zeroed so the text cannot spawn new pages.
      const range = doc.bufferedPageRange();
      for (let i = range.start; i < range.start + range.count; i += 1) {
        doc.switchToPage(i);
        const bottom = doc.page.margins.bottom;
        doc.page.margins.bottom = 0;
        doc
          .font('Helvetica')
          .fontSize(8)
          .fillColor(COLORS.muted)
          .text(
            `${model.referenceNumber}  |  Confidential - RA 10173 Data Privacy Act  |  Page ${i + 1} of ${range.count}`,
            MARGIN,
            doc.page.height - 35,
            { width: doc.page.width - MARGIN * 2, align: 'center', lineBreak: false }
          );
        doc.page.margins.bottom = bottom;
      }
      doc.end();
    } catch (err) {
      reject(err);
    }
  });
}

module.exports = { buildApplicationPdf, formatManila };
