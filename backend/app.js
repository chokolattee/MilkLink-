const express = require('express');
const helmet = require('helmet');
const cors = require('cors');

const env = require('./config/env');
const routes = require('./routes');
const { apiLimiter } = require('./middleware/rateLimits');
const { rejectOperatorKeys } = require('./middleware/sanitize');
const { notFound, errorHandler } = require('./middleware/errorHandler');

const app = express();

app.disable('x-powered-by');
app.set('trust proxy', 1);
// Express 5 defaults to the simple query parser (no nested objects), which
// also blocks ?field[$ne]=x style injection.
app.set('query parser', 'simple');

app.use(helmet());
app.use(
  cors({
    origin(origin, callback) {
      // Mobile clients send no Origin header; browsers must be on the allow-list.
      if (!origin || env.corsOrigins.includes(origin)) return callback(null, true);
      return callback(null, false);
    },
    allowedHeaders: ['Authorization', 'Content-Type', 'Idempotency-Key', 'X-Applicant-Token', 'X-Setup-Secret'],
    maxAge: 600,
  })
);
app.use(express.json({ limit: '1mb' }));
app.use(express.urlencoded({ extended: false, limit: '1mb' }));
app.use(rejectOperatorKeys);
app.use('/api', apiLimiter);

app.use('/api/v1', routes);

app.use(notFound);
app.use(errorHandler);

module.exports = app;
