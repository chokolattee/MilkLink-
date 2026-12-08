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
    if (!result.success) return next(ApiError.badRequest('Validation failed', formatIssues(result.error)));
    req.valid = req.valid || {};
    req.valid[source] = result.data;
    return next();
  };
}

module.exports = { validate, formatIssues };
