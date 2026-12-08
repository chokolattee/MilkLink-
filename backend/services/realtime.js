// Socket.IO: authenticated connections, one private room per user.
// Services emit through emitToUser without importing server.js.
const { User } = require('../models');
const tokens = require('./tokenService');
const { needsActivation } = require('../utils/permissions');

let io = null;

/** Verifies the access token sent in the handshake (auth.token). */
async function authenticateSocket(socket, next) {
  try {
    const raw = (socket.handshake.auth && socket.handshake.auth.token) || '';
    const payload = tokens.verifyAccessToken(raw.replace(/^Bearer /, ''));
    const user = await User.findById(payload.sub).select('+tokenVersion');
    if (!user || user.tokenVersion !== payload.tv || user.accountStatus !== 'Active' || needsActivation(user)) {
      return next(new Error('UNAUTHENTICATED'));
    }
    socket.data.userId = String(user._id);
    // Access tokens are short-lived; the socket is closed when the token expires
    // and the client reconnects with a fresh one.
    if (payload.exp) {
      const ms = payload.exp * 1000 - Date.now();
      socket.data.expiryTimer = setTimeout(() => socket.disconnect(true), Math.max(ms, 0));
    }
    return next();
  } catch {
    return next(new Error('UNAUTHENTICATED'));
  }
}

function setIo(instance) {
  io = instance;
  if (!io) return;
  io.use((socket, next) => {
    authenticateSocket(socket, next);
  });
  io.on('connection', (socket) => {
    socket.join(`user:${socket.data.userId}`);
    socket.on('disconnect', () => clearTimeout(socket.data.expiryTimer));
  });
}

function emitToUser(userId, event, payload) {
  if (io && userId) io.to(`user:${userId}`).emit(event, payload);
}

/** Forces a user's sockets to disconnect (e.g. on deactivation or logout-all). */
function disconnectUser(userId) {
  if (io && userId) io.in(`user:${userId}`).disconnectSockets(true);
}

module.exports = { setIo, emitToUser, disconnectUser };
