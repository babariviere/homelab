'use strict';

// Keep the request URL, Host and TLS identity. Only the socket destination
// changes. Use the Undici version shipped in the pinned app image.
const { Agent, buildConnector, getGlobalDispatcher, setGlobalDispatcher } = require('undici');
const pds = 'https://pds.babariviere.com';
const connect = buildConnector({});
const local = new Agent({
  connect: (options, callback) => connect({
    ...options, hostname: 'caddy', port: '8443', servername: new URL(pds).hostname,
  }, callback),
});

setGlobalDispatcher(getGlobalDispatcher().compose(next => (options, handler) => {
  if (String(options.origin) !== pds) return next(options, handler);
  // Tranquil can take several minutes to produce the first byte of a CAR.
  return local.dispatch({ ...options, headersTimeout: 600_000 }, handler);
}));
