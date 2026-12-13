// URL privacy: download links and content page refs carry no database ids.
// pdfkit loads fontkit (ESM), which Jest cannot require; PDF rendering is not
// under test here, so stand it in.
jest.mock('pdfkit', () => function PDFDocument() {});
const exporter = require('../../services/reportExport');
const { newContentRef, CONTENT_REF } = require('../../models/Content');
const v = require('../../validators/contentValidators');

const user = { _id: '65f123456789abcdef123456', tokenVersion: 0 };

describe('report download codes', () => {
  test('the code is opaque: no account id, filters or JWT', () => {
    const code = exporter.issueDownloadCode(user, 'donations', 'csv', { donor: 'Jane' });
    expect(code).toMatch(/^[A-Za-z0-9_-]{43}$/);
    expect(code).not.toContain('.');
    expect(Buffer.from(code, 'base64url').toString('latin1')).not.toContain(user._id);
  });

  test('a code works once', () => {
    const code = exporter.issueDownloadCode(user, 'donations', 'csv', {});
    const payload = exporter.redeemDownloadCode(code);
    expect(payload.sub).toBe(user._id);
    expect(payload.key).toBe('donations');
    expect(() => exporter.redeemDownloadCode(code)).toThrow(/expired or was already used/);
  });

  test('print links carry a distinct purpose', () => {
    const code = exporter.issueDownloadCode(user, 'inventory', 'pdf', {}, 'print');
    expect(exporter.redeemDownloadCode(code).purpose).toBe('print');
  });

  test('unknown codes are refused', () => {
    expect(() => exporter.redeemDownloadCode('x'.repeat(43))).toThrow();
    expect(() => exporter.redeemDownloadCode(undefined)).toThrow();
  });
});

describe('content refs', () => {
  test('refs are random 22-character base64url strings', () => {
    const a = newContentRef();
    const b = newContentRef();
    expect(a).toMatch(CONTENT_REF);
    expect(a).not.toBe(b);
  });

  test('detail params accept a ref or a legacy ObjectId, nothing else', () => {
    expect(v.typeRefParam.safeParse({ type: 'events', id: newContentRef() }).success).toBe(true);
    expect(v.typeRefParam.safeParse({ type: 'events', id: '65f123456789abcdef123456' }).success).toBe(true);
    expect(v.typeRefParam.safeParse({ type: 'events', id: 'jane@example.com' }).success).toBe(false);
    expect(v.typeRefParam.safeParse({ type: 'events', id: { $ne: null } }).success).toBe(false);
  });
});
