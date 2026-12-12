// Dispensing confirmation: one A4 page (more if many bottles) signed by the
// person who received the milk at hand-over.
const fs = require('fs');
const PDFDocument = require('pdfkit');
const { logoPath } = require('../../config/contracts');
const { formatManila } = require('./applicationPdf');

const COLORS = { primary: '#0B4F9C', heading: '#0A1F44', text: '#3C4555', muted: '#6B7280', line: '#C9D6EA' };
const MARGIN = 50;

function ensureSpace(doc, height) {
  if (doc.y + height > doc.page.height - doc.page.margins.bottom) doc.addPage();
}

function heading(doc, title) {
  ensureSpace(doc, 50);
  doc.moveDown(0.8);
  doc.font('Helvetica-Bold').fontSize(12).fillColor(COLORS.primary).text(title, MARGIN);
  const y = doc.y + 2;
  doc.moveTo(MARGIN, y).lineTo(doc.page.width - MARGIN, y).lineWidth(0.8).strokeColor(COLORS.line).stroke();
  doc.moveDown(0.5);
}

function row(doc, label, value) {
  ensureSpace(doc, 18);
  const y = doc.y;
  doc.font('Helvetica-Bold').fontSize(9.5).fillColor(COLORS.heading).text(label, MARGIN, y, { width: 170 });
  doc.font('Helvetica').fontSize(10).fillColor(COLORS.text).text(value == null || value === '' ? '-' : String(value), MARGIN + 175, y, { width: doc.page.width - MARGIN * 2 - 175 });
  doc.moveDown(0.3);
}

/**
 * model: {
 *   requestNumber, recipientCode, recipientName, childName, requestType, facility, ward,
 *   requestedQuantityMl, dispensedQuantityMl, quantityReceivedMl, method,
 *   bottles: [{ batchNumber, bottleNumber, storageUnit, quantityMl, expirationDate }],
 *   dispensedAt, releasedBy, receivedByName, relationship, handedOverAt, signaturePng
 * }
 */
function buildDispensingPdf(model) {
  return new Promise((resolve, reject) => {
    const doc = new PDFDocument({
      size: 'A4',
      margin: MARGIN,
      bufferPages: true,
      info: { Title: `MilkLink Dispensing Confirmation ${model.requestNumber}`, Author: 'Pasig City Human Milk Bank' },
    });
    const chunks = [];
    doc.on('data', (c) => chunks.push(c));
    doc.on('end', () => resolve(Buffer.concat(chunks)));
    doc.on('error', reject);

    try {
      const top = doc.y;
      if (fs.existsSync(logoPath)) doc.image(logoPath, MARGIN, top, { fit: [64, 64] });
      doc.font('Helvetica-Bold').fontSize(16).fillColor(COLORS.heading).text('Pasig City Human Milk Bank', MARGIN + 80, top + 4);
      doc.font('Helvetica').fontSize(12).fillColor(COLORS.primary).text('Donor Milk Dispensing Confirmation', MARGIN + 80);
      doc.font('Helvetica').fontSize(9).fillColor(COLORS.text).text(`Request ID: ${model.requestNumber}`, MARGIN + 80);
      doc.x = MARGIN;
      doc.y = Math.max(doc.y, top + 72);

      heading(doc, 'Recipient');
      row(doc, 'Recipient code', model.recipientCode);
      row(doc, 'Parent / guardian', model.recipientName);
      row(doc, 'Patient (child)', model.childName);
      row(doc, 'Request type', [model.requestType, model.facility, model.ward].filter(Boolean).join(' / '));

      heading(doc, 'Milk released');
      row(doc, 'Requested volume', `${model.requestedQuantityMl} mL`);
      row(doc, 'Released volume', `${model.dispensedQuantityMl} mL`);
      row(doc, 'Actual quantity received', `${model.quantityReceivedMl} mL`);
      row(doc, 'Release method', model.method);
      row(doc, 'Dispensed on', model.dispensedAt ? formatManila(model.dispensedAt) : null);
      row(doc, 'Releasing personnel', model.releasedBy);

      heading(doc, 'Batch and bottle details');
      ensureSpace(doc, 20);
      const cols = [MARGIN, MARGIN + 110, MARGIN + 170, MARGIN + 290, MARGIN + 360];
      const head = ['Batch', 'Bottle', 'Fridge', 'Volume', 'Expires'];
      let y = doc.y;
      doc.font('Helvetica-Bold').fontSize(9).fillColor(COLORS.heading);
      head.forEach((h, i) => doc.text(h, cols[i], y, { lineBreak: false }));
      doc.y = y + 14;
      doc.font('Helvetica').fontSize(9).fillColor(COLORS.text);
      for (const b of model.bottles) {
        ensureSpace(doc, 14);
        y = doc.y;
        const cells = [b.batchNumber, `#${b.bottleNumber}`, b.storageUnit, `${b.quantityMl} mL`, b.expirationDate ? new Date(b.expirationDate).toISOString().slice(0, 10) : '-'];
        cells.forEach((c, i) => doc.text(c == null ? '-' : String(c), cols[i], y, { lineBreak: false }));
        doc.y = y + 13;
      }
      doc.x = MARGIN;

      heading(doc, 'Received by');
      row(doc, 'Full name', model.receivedByName);
      row(doc, 'Relationship to patient', model.relationship);
      row(doc, 'Hand-over date and time', formatManila(model.handedOverAt));
      ensureSpace(doc, 130);
      doc.moveDown(0.4);
      doc.font('Helvetica-Bold').fontSize(9.5).fillColor(COLORS.heading).text('Signature', MARGIN);
      const sigY = doc.y + 4;
      doc.image(model.signaturePng, MARGIN, sigY, { fit: [240, 90] });
      doc.y = sigY + 94;
      doc.moveTo(MARGIN, doc.y).lineTo(MARGIN + 240, doc.y).lineWidth(0.6).strokeColor(COLORS.text).stroke();
      doc.moveDown(0.3);
      doc.font('Helvetica').fontSize(9).fillColor(COLORS.text).text(`Signed electronically on ${formatManila(model.handedOverAt)}`, MARGIN);

      const range = doc.bufferedPageRange();
      for (let i = range.start; i < range.start + range.count; i += 1) {
        doc.switchToPage(i);
        const bottom = doc.page.margins.bottom;
        doc.page.margins.bottom = 0;
        doc
          .font('Helvetica')
          .fontSize(8)
          .fillColor(COLORS.muted)
          .text(`${model.requestNumber}  |  Confidential - RA 10173 Data Privacy Act  |  Page ${i + 1} of ${range.count}`, MARGIN, doc.page.height - 35, {
            width: doc.page.width - MARGIN * 2,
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

module.exports = { buildDispensingPdf };
