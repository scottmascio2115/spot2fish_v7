// Local stand-ins for every service the journey suite's app would otherwise
// reach over the internet. One Node process, no dependencies:
//
//   HTTP  (E2E_STUB_PORT, default 4010)
//     POST /azure/chat                    Azure OpenAI chat completions (Skipper)
//     POST /contentsafety/image:analyze   Azure AI Content Safety (photo moderation)
//     GET  /reverse, /search              Nominatim (spot geocoding)
//     GET  /points/{lat},{lon}            National Weather Service points (404 south of the equator)
//     GET  /gridpoints/TST/1,1/forecast   National Weather Service forecast (14 periods from today, UTC)
//     GET  /__calls?kind=azure|moderation|geocode|nws   what the app sent, for assertions
//     GET  /__mail?to=someone@example.test          mail the SMTP sink received
//     GET  /health
//   SMTP  (E2E_SMTP_PORT, default 4025)   accepts every message, keeps it in memory
//
// Started by Playwright (`webServer` in playwright.config.ts) for the journey
// projects only. The app is pointed here by the CI `e2e` job's environment and
// the E2E_REAL_BACKENDS block in config/environments/test.rb. Nothing here is
// reachable from, or used by, a deployed environment.
import http from 'node:http';
import net from 'node:net';

const HTTP_PORT = Number(process.env.E2E_STUB_PORT || 4010);
const SMTP_PORT = Number(process.env.E2E_SMTP_PORT || 4025);

// A photo this many pixels tall is reported as unsafe, so a journey can drive
// the "flagged photo" path with a fixture it builds itself. The app sends every
// photo to moderation as a stripped JPEG (no larger than 2048 px, so a small
// fixture keeps its size): pixel dimensions survive that, bytes and comments do not.
export const UNSAFE_PHOTO_HEIGHT = 17;

const calls = { azure: [], moderation: [], geocode: [], nws: [] };
const mail = [];

function readBody(req) {
  return new Promise((resolve) => {
    const chunks = [];
    req.on('data', (chunk) => chunks.push(chunk));
    req.on('end', () => resolve(Buffer.concat(chunks)));
  });
}

function json(res, status, payload) {
  const body = JSON.stringify(payload);
  res.writeHead(status, { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(body) });
  res.end(body);
}

function parseJson(buffer) {
  try {
    return JSON.parse(buffer.toString('utf8'));
  } catch {
    return null;
  }
}

async function azureChat(req, res) {
  const payload = parseJson(await readBody(req));
  const messages = payload?.messages ?? [];
  const lastUser = [...messages].reverse().find((message) => message.role === 'user');
  calls.azure.push({ at: Date.now(), prompt: lastUser?.content ?? '', messages: messages.length });
  json(res, 200, {
    choices: [{
      message: {
        role: 'assistant',
        content: `Stubbed Skipper says: throw a chartreuse spinnerbait along the weed line. (You asked: ${lastUser?.content ?? ''})`,
      },
    }],
  });
}

const isJpeg = (bytes) => bytes.length > 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff;

// Width and height from a JPEG's start-of-frame segment (SOF0..SOF15, not
// DHT/JPG/DAC), or nulls when the bytes are not a JPEG or have no frame.
function jpegSize(bytes) {
  if (!isJpeg(bytes)) return { width: null, height: null };
  let offset = 2;
  while (offset + 3 < bytes.length) {
    if (bytes[offset] !== 0xff) return { width: null, height: null };
    const marker = bytes[offset + 1];
    if (marker === 0xff) { offset += 1; continue; }
    if (marker === 0x01 || (marker >= 0xd0 && marker <= 0xd9)) { offset += 2; continue; }
    const length = bytes.readUInt16BE(offset + 2);
    if (marker >= 0xc0 && marker <= 0xcf && ![0xc4, 0xc8, 0xcc].includes(marker) && offset + 8 < bytes.length) {
      return { height: bytes.readUInt16BE(offset + 5), width: bytes.readUInt16BE(offset + 7) };
    }
    offset += 2 + length;
  }
  return { width: null, height: null };
}

async function analyzeImage(req, res) {
  const payload = parseJson(await readBody(req));
  const bytes = Buffer.from(payload?.image?.content ?? '', 'base64');
  const jpeg = isJpeg(bytes);
  const { width, height } = jpegSize(bytes);
  const unsafe = jpeg && height === UNSAFE_PHOTO_HEIGHT;
  calls.moderation.push({ at: Date.now(), bytes: bytes.length, jpeg, width, height, unsafe });
  json(res, 200, {
    categoriesAnalysis: ['Hate', 'SelfHarm', 'Sexual', 'Violence'].map((category) => ({
      category, severity: unsafe && category === 'Violence' ? 6 : 0,
    })),
  });
}

const PLACE = { city: 'Stubhaven', state: 'Florida', country: 'United States', country_code: 'us' };

function reverseGeocode(url, res) {
  const lat = url.searchParams.get('lat');
  const lon = url.searchParams.get('lon');
  calls.geocode.push({ at: Date.now(), kind: 'reverse', lat, lon });
  json(res, 200, {
    place_id: 1, lat, lon, display_name: 'Stubhaven, Florida, United States', address: PLACE,
  });
}

function forwardGeocode(url, res) {
  calls.geocode.push({ at: Date.now(), kind: 'search', q: url.searchParams.get('q') });
  json(res, 200, [{
    place_id: 1, lat: '26.93', lon: '-82.05', display_name: 'Stubhaven, Florida, United States', address: PLACE,
  }]);
}

// The National Weather Service (NwsForecast). The app's base URL is this
// server's root (config/environments/test.rb), so the forecast URL named here
// passes the client's same-host and /gridpoints/ checks. Positions south of
// the equator are "outside coverage", as anywhere outside the US is for NWS.
const NWS_FORECAST_PATH = '/gridpoints/TST/1,1/forecast';
const DAY_NAMES = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];

function nwsPoints(req, url, res) {
  const position = decodeURIComponent(url.pathname.slice('/points/'.length));
  calls.nws.push({ at: Date.now(), kind: 'points', position });
  const lat = Number(position.split(',')[0]);
  if (!(lat >= 0)) return json(res, 404, { title: 'Data Unavailable For Requested Point' });
  return json(res, 200, { properties: { forecast: `http://${req.headers.host}${NWS_FORECAST_PATH}` } });
}

// 14 twelve-hour periods from 06:00 UTC today: the first with a gust, the
// second with no rain chance.
function nwsForecast(res) {
  calls.nws.push({ at: Date.now(), kind: 'forecast' });
  const first = new Date();
  first.setUTCHours(6, 0, 0, 0);
  const periods = Array.from({ length: 14 }, (_unused, index) => {
    const starts = new Date(first.getTime() + index * 12 * 3600 * 1000);
    const ends = new Date(starts.getTime() + 12 * 3600 * 1000);
    const day = DAY_NAMES[starts.getUTCDay()];
    return {
      number: index + 1,
      name: index % 2 === 0 ? day : `${day} Night`,
      startTime: starts.toISOString().replace(/\.\d{3}Z$/, '+00:00'),
      endTime: ends.toISOString().replace(/\.\d{3}Z$/, '+00:00'),
      temperature: index % 2 === 0 ? 68 : 51,
      temperatureUnit: 'F',
      probabilityOfPrecipitation: { unitCode: 'wmoUnit:percent', value: index === 1 ? null : 10 * (index % 5) },
      windSpeed: '10 to 15 mph',
      windDirection: 'NW',
      shortForecast: index % 2 === 0 ? 'Partly Sunny' : 'Mostly Clear',
      detailedForecast: index === 0 ? 'Partly sunny. Northwest wind 10 to 15 mph, with gusts as high as 25 mph.' : 'Fair.',
    };
  });
  json(res, 200, { properties: { periods } });
}

const httpServer = http.createServer(async (req, res) => {
  const url = new URL(req.url, `http://${req.headers.host}`);
  const route = `${req.method} ${url.pathname}`;

  if (route === 'GET /health') return json(res, 200, { ok: true });
  if (route === 'POST /azure/chat') return azureChat(req, res);
  if (route === 'POST /contentsafety/image:analyze') return analyzeImage(req, res);
  if (route === 'GET /reverse') return reverseGeocode(url, res);
  if (route === 'GET /search') return forwardGeocode(url, res);
  if (route.startsWith('GET /points/')) return nwsPoints(req, url, res);
  if (route === `GET ${NWS_FORECAST_PATH}`) return nwsForecast(res);
  if (route === 'GET /__calls') return json(res, 200, calls[url.searchParams.get('kind')] ?? []);
  if (route === 'GET /__mail') {
    const to = (url.searchParams.get('to') ?? '').toLowerCase();
    return json(res, 200, mail.filter((message) => !to || message.to.includes(to)));
  }
  return json(res, 404, { error: `No stub for ${route}` });
});

function decodeQuotedPrintable(text) {
  const bytes = text
    .replace(/=\r?\n/g, '')
    .replace(/=([0-9A-F]{2})/g, (_match, hex) => String.fromCharCode(parseInt(hex, 16)));
  return Buffer.from(bytes, 'latin1').toString('utf8');
}

// Decodes one MIME entity by what its own headers say. A mail is only
// quoted-printable when a line needs it; a plain 7bit body must be left alone,
// or "token=98ab..." in a link would be read as an escape.
function decodeEntity(entity) {
  const split = entity.search(/\r?\n\r?\n/);
  const head = split < 0 ? entity : entity.slice(0, split);
  const body = split < 0 ? '' : entity.slice(split).replace(/^\r?\n\r?\n/, '');
  const boundary = head.match(/^Content-Type:\s*multipart\/[^]*?boundary="?([^";\r\n]+)"?/im)?.[1];
  if (boundary) {
    return body.split(`--${boundary}`).slice(1).filter((part) => !part.startsWith('--')).map(decodeEntity).join('\n');
  }
  const encoding = head.match(/^Content-Transfer-Encoding:\s*([\w-]+)/im)?.[1]?.toLowerCase();
  if (encoding === 'quoted-printable') return decodeQuotedPrintable(body);
  if (encoding === 'base64') return Buffer.from(body, 'base64').toString('utf8');
  return body;
}

// Subjects with an emoji arrive as RFC 2047 encoded words (=?UTF-8?Q?...?=).
function decodeEncodedWords(value) {
  return value
    .replace(/\?=\s+=\?/g, '?==?')
    .replace(/=\?UTF-8\?([QB])\?([^?]*)\?=/gi, (_match, encoding, text) => {
      if (encoding.toUpperCase() === 'B') return Buffer.from(text, 'base64').toString('utf8');
      const bytes = text.replace(/_/g, ' ').replace(/=([0-9A-F]{2})/gi, (_hex, pair) => String.fromCharCode(parseInt(pair, 16)));
      return Buffer.from(bytes, 'latin1').toString('utf8');
    });
}

function storeMessage(envelope, raw) {
  const [head] = raw.split(/\r?\n\r?\n/, 1);
  const header = (name) => {
    const match = head.match(new RegExp(`^${name}:\\s*(.*(?:\\r?\\n[ \\t].*)*)`, 'im'));
    return match ? match[1].replace(/\r?\n[ \t]+/g, ' ').trim() : '';
  };
  mail.push({
    at: Date.now(),
    from: envelope.from,
    to: envelope.to,
    subject: decodeEncodedWords(header('Subject')),
    body: decodeEntity(raw),
  });
}

const smtpServer = net.createServer((socket) => {
  let buffer = '';
  let inData = false;
  let envelope = { from: '', to: [] };
  const say = (line) => socket.write(`${line}\r\n`);
  const address = (line) => (line.match(/<([^>]*)>/)?.[1] ?? '').toLowerCase();

  socket.setEncoding('latin1');
  socket.on('error', () => {});
  say('220 e2e-mail-sink ESMTP');

  socket.on('data', (chunk) => {
    buffer += chunk;
    for (;;) {
      if (inData) {
        const end = buffer.indexOf('\r\n.\r\n');
        if (end === -1) return;
        storeMessage(envelope, buffer.slice(0, end).replace(/^\.\./gm, '.'));
        buffer = buffer.slice(end + 5);
        inData = false;
        envelope = { from: '', to: [] };
        say('250 Queued');
        continue;
      }
      const eol = buffer.indexOf('\r\n');
      if (eol === -1) return;
      const line = buffer.slice(0, eol);
      buffer = buffer.slice(eol + 2);
      const verb = line.slice(0, 4).toUpperCase();
      if (verb === 'EHLO' || verb === 'HELO') say('250 e2e-mail-sink');
      else if (verb === 'MAIL') { envelope.from = address(line); say('250 OK'); }
      else if (verb === 'RCPT') { envelope.to.push(address(line)); say('250 OK'); }
      else if (verb === 'DATA') { inData = true; say('354 End data with <CR><LF>.<CR><LF>'); }
      else if (verb === 'RSET' || verb === 'NOOP') say('250 OK');
      else if (verb === 'QUIT') { say('221 Bye'); socket.end(); }
      else say('502 Command not implemented');
    }
  });
});

httpServer.listen(HTTP_PORT, '127.0.0.1', () => console.log(`[stubs] HTTP on 127.0.0.1:${HTTP_PORT}`));
smtpServer.listen(SMTP_PORT, '127.0.0.1', () => console.log(`[stubs] SMTP on 127.0.0.1:${SMTP_PORT}`));
