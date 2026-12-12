const ApiError = require('../utils/ApiError');

function formatIssues(error) {
  return error.issues.map((i) => ({ field: i.path.join('.'), message: i.message }));
}

/**
 * Validates req[source] with a Zod schema. Unknown keys are stripped, which
 * blocks mass assignment. Parsed data goes to req.valid[source]
 * (Express 5 does not allow replacing req.query).
 */
function validate(schema, source = 'body') {
  return (req, res, next) => {
    const result = schema.safeParse(req[source] ?? {});
    if (!result.success) {
      const issues = formatIssues(result.error);
      // The reasons go in the message too, so every client shows why, not just "Validation failed".
      const reasons = issues.map((i) => (i.field ? `${i.field}: ${i.message}` : i.message)).join('; ');
      return next(ApiError.badRequest(`Validation failed: ${reasons}`.slice(0, 500), issues));
    }
    req.valid = req.valid || {};
    req.valid[source] = result.data;
    return next();
  };
}

module.exports = { validate, formatIssues };
