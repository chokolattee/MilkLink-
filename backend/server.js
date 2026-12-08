const http = require('http');
const { Server } = require('socket.io');

const env = require('./config/env');
const app = require('./app');
const { connectDatabase, disconnectDatabase } = require('./config/database');
const realtime = require('./services/realtime');

async function start() {
  await connectDatabase();
  // Builds every declared index (unique constraints included) before serving.
  const models = require('./models');
  await Promise.all(Object.values(models).filter((m) => m && typeof m.syncIndexes === 'function').map((m) => m.createIndexes()));

  const server = http.createServer(app);
  server.requestTimeout = 60000;

  const io = new Server(server, { cors: { origin: env.corsOrigins } });
  realtime.setIo(io); // authenticates sockets and joins per-user rooms

  server.listen(env.port, () => console.log(`MilkLink API listening on port ${env.port}`));
  const jobs = require('./services/jobs');
  if (env.jobs.enabled) jobs.start(env.jobs.intervalMinutes);

  const shutdown = (signal) => {
    console.log(`${signal} received, shutting down`);
    jobs.stop();
    io.close();
    server.close(async () => {
      await disconnectDatabase();
      process.exit(0);
    });
  };
  process.on('SIGINT', shutdown);
  process.on('SIGTERM', shutdown);
}

start().catch((err) => {
  console.error('Failed to start server:', err.message);
  process.exit(1);
});
