# API response contract

All backend endpoints live under `/api/v1` and return JSON.

Success:

```json
{ "success": true, "data": {}, "meta": { "page": 1, "limit": 20, "total": 0, "pages": 0 } }
```

`meta` is present only for paginated lists.

Error:

```json
{ "success": false, "error": { "code": "VALIDATION_ERROR", "message": "Readable message", "details": [] } }
```

| Code | HTTP | Meaning |
|---|---|---|
| `VALIDATION_ERROR` | 400 / 413 | Bad input. `details` lists `{ field, message }`. |
| `UNAUTHENTICATED` | 401 | Missing, invalid or expired token. Try `/auth/refresh` once, then log in. |
| `TEMP_PASSWORD_EXPIRED` | 401 | Temporary password expired. Staff must reset it. |
| `FORBIDDEN` | 403 | Role or permission missing. |
| `ACTIVATION_REQUIRED` | 403 | Accept Terms/Privacy and change the temporary password first. |
| `NOT_FOUND` | 404 | Record missing or not visible to this user. |
| `CONFLICT` | 409 | State conflict or duplicate. |
| `PDF_NOT_READY` | 409 | Signed PDF not generated yet; `details.pdfStatus` tells why. |
| `SETUP_COMPLETE` | 410 | Initial SuperAdmin setup already done. |
| `RATE_LIMITED` / `ACCOUNT_LOCKED` | 429 | Too many requests or failed logins. |
| `INTERNAL_ERROR` | 500 | Unexpected failure. |

## Headers

- `Authorization: Bearer <accessToken>` on protected routes.
- `Idempotency-Key: <uuid v4>` is required on application submissions. Reuse the same key when retrying the same submission.
- `X-Applicant-Token: <token>` lets an applicant without an account read their own application and signed PDF for 24 hours. The token is returned on submission.

## Application submission (multipart/form-data)

`POST /donor-applications` takes these fields:

- `data`: the application as a JSON string.
- `signature`: a PNG image, required.
- `labDocuments`: up to 5 files.

`POST /recipient-applications` takes these fields:

- `data`: the application as a JSON string.
- `signature`: a PNG image, required.
- `prescription`: up to 3 files.
- `clinicalAbstract`: up to 3 files.
- `supportingDocuments`: up to 5 files.

Questions and option values come from `donor-application.json` and
`recipient-application.json`. Answers are grouped by section id. When an
"Other" option is chosen, the specification goes in `<questionId>Other`.

## Files

Files are stored in Cloudinary. Private files (medical documents, signatures,
signed PDFs, profile images) never expose a permanent URL. To view one, call
`GET /files/:id/access` or `GET /<kind>-applications/:id/pdf`. Either returns
`{ url, expiresAt }`, a signed link that expires after a few minutes.

Status values come from `statuses.json`. Roles come from `roles.json`. Dart and
JavaScript read these files and do not redefine them.
