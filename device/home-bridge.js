/**
 * Home bridge: listens on 127.0.0.1:8765 and serves the QML Home (ES5, runs on node 0.12).
 *
 *   GET  /apps              -> { apps:[{id,title,icon,folder,accent}], dock:[ids], columns }
 *   GET  /icon?id=<appId>   -> the app's icon image
 *   GET  /launch?id=<appId> -> launches the app via luna (launch-app.sh)
 *   GET  /nav               -> { type, ssid, ip, online }
 *   GET  /stats             -> { cpu, memFreeMb, memTotalMb, diskFreeGb }
 *   GET  /inputs            -> external inputs from com.webos.service.eim
 *   GET  /config            -> home-config.json (dock / hide / order / columns)
 *   POST /config            -> merge dock / hide / order / columns into home-config.json
 *   GET  /key?c=<code>      -> logs an unknown remote key code to /tmp/keys.log
 *
 * The Home QML talks to it with XMLHttpRequest.
 */
var http = require('http');
var url = require('url');
var fs = require('fs');
var path = require('path');
var execFile = require('child_process').execFile;

var PORT = 8765;
var HELPER = '/var/luna/preferences/webosbrew/launch-app.sh';
var CONFIG = '/var/luna/preferences/webosbrew/home-config.json';
var ID_RE = /^[A-Za-z0-9._-]{3,80}$/;

// Apps that are noise on a TV home screen (system plumbing, our own daemons).
var EXCLUDE = {
  'com.webos.app.fullhome': 1,
  'com.webos.app.home': 1,
  'com.webos.app.webapphost': 1,
  'com.webos.app.inputcommon': 1,
  'com.webos.app.actionhandler': 1,
  'com.webos.app.adapp': 1,
  'com.webos.app.notificationcenter': 1,
  'com.webos.app.systemmusic': 1,
  'com.webos.app.dvrpopup': 1,
  'com.webos.app.firstuse': 1,
  'com.webos.app.eula': 1,
  'com.webos.app.cmp-client': 1,
  'com.webos.app.crb': 1,
  'com.webos.app.cheeringtv': 1,
  'com.webos.app.facebooklogin': 1,
  'com.webos.app.iot-thirdparty-login': 1,
  'com.webos.app.livecudb': 1,
  'com.webos.app.livedmost': 1,
  'com.webos.app.livehbbtv': 1,
  'com.webos.app.magicnum': 1,
  'com.webos.app.onetouchsoundtuning': 1,
  'com.webos.app.sync-demo': 1,
  'com.webos.app.store-demo': 1,
  'com.webos.app.tvhotkey': 1,
  'com.webos.app.factorywin': 1,
  'com.webos.app.installation': 1,
  'com.webos.app.brandshop': 1,
  'amazon.alexa.view': 1,
  'com.palmdts.devmode': 1,
  'com.webos.app.btspeakerapp': 1,
  'com.webos.app.remotesetting': 1,
  'com.webos.app.care365': 1,
  'com.webos.app.membership': 1,
  'com.webos.app.dangbei-card': 1,
  'com.webos.app.dangbei-overlay': 1,
  'com.webos.app.tvsimpleviewer': 1,
  'com.webos.app.screensaver': 1
};

// Useful system apps worth a tile even though systemApp is true.
var ALLOW_SYSTEM = {
  'com.webos.app.livetv': 1,
  'com.webos.app.hdmi1': 1,
  'com.webos.app.hdmi2': 1,
  'com.webos.app.hdmi3': 1,
  'com.webos.app.hdmi4': 1,
  'com.palm.app.settings': 1,
  'com.webos.app.photovideo': 1,
  'com.webos.app.music': 1,
  'com.webos.app.miracast': 1,
  'com.webos.app.browser': 1,
  'com.webos.app.discovery': 1
};

var DEFAULT_CONFIG = {
  dock: [],
  hide: ['com.webos.app.livetv'],
  order: [],
  columns: 6
};

var cache = { at: 0, apps: [] };

function readConfig() {
  var cfg = JSON.parse(JSON.stringify(DEFAULT_CONFIG));
  try {
    var user = JSON.parse(fs.readFileSync(CONFIG, 'utf8'));
    if (Array.isArray(user.dock)) cfg.dock = user.dock;
    if (Array.isArray(user.hide)) cfg.hide = user.hide;
    if (Array.isArray(user.order)) cfg.order = user.order;
    if (user.columns) cfg.columns = Math.max(4, Math.min(7, user.columns));
  } catch (e) {}
  return cfg;
}

function collect(cb) {
  execFile('luna-send', ['-n', '1', 'luna://com.webos.applicationManager/listApps', '{}'], { timeout: 8000 }, function (err, stdout) {
    if (err) return cb(err.message);
    var data;
    try {
      data = JSON.parse(stdout);
    } catch (e) {
      return cb('bad json from listApps');
    }
    var apps = [];
    (data.apps || []).forEach(function (a) {
      if (!a || !a.id || !a.title) return;
      if (EXCLUDE[a.id]) return;
      if (ALLOW_SYSTEM[a.id]) {
        // curated system apps: show even when the firmware marks them hidden
      } else {
        if (a.visible === false) return;
        if (a['class'] && a['class'].hidden) return;
        if (a.systemApp) return;
      }
      apps.push({
        id: a.id,
        title: a.title,
        icon: a.icon || 'icon.png',
        folder: a.folderPath || '',
        accent: typeof a.iconColor === 'string' ? a.iconColor : ''
      });
    });
    apps.sort(function (x, y) { return x.title.localeCompare(y.title, 'ru'); });
    cache = { at: Date.now(), apps: apps };
    cb(null, apps);
  });
}

function getApps(cb) {
  if (Date.now() - cache.at < 60000 && cache.apps.length) return cb(null, cache.apps);
  collect(cb);
}

function luna(uri, cb) {
  execFile('luna-send', ['-n', '1', uri, '{}'], { timeout: 6000 }, function (err, stdout) {
    if (err) return cb(null);
    try {
      cb(JSON.parse(stdout));
    } catch (e) {
      cb(null);
    }
  });
}

function reply(res, code, type, body) {
  res.writeHead(code, { 'Content-Type': type });
  res.end(body);
}

function json(res, obj) {
  reply(res, 200, 'application/json', JSON.stringify(obj));
}

http.createServer(function (req, res) {
  fs.appendFileSync('/tmp/bridge-access.log', new Date().toISOString() + ' ' + req.url + '\n');
  var q = url.parse(req.url, true);
  var id = (q.query.id || '').toString();

  if (q.pathname === '/apps') {
    return getApps(function (err, apps) {
      if (err) return reply(res, 500, 'text/plain', String(err).slice(0, 200));
      var cfg = readConfig();
      var hidden = {};
      cfg.hide.forEach(function (h) { hidden[h] = 1; });
      var byId = {};
      apps.forEach(function (a) { byId[a.id] = a; });
      var dock = cfg.dock.filter(function (d) { return byId[d] && !hidden[d]; }).slice(0, 6);
      var list = apps.filter(function (a) { return !hidden[a.id]; });
      // saved home order (dock + grid) wins over the alphabetical one
      if (cfg.order && cfg.order.length) {
        var ordered = [], used = {};
        cfg.order.forEach(function (oid) {
          var oa = byId[oid];
          if (oa && !hidden[oid] && !used[oid]) { ordered.push(oa); used[oid] = 1; }
        });
        list.forEach(function (a) { if (!used[a.id]) ordered.push(a); });
        list = ordered;
      }
      json(res, { apps: list, dock: dock, columns: cfg.columns });
    });
  }

  if (q.pathname === '/icon') {
    if (!ID_RE.test(id)) return reply(res, 400, 'text/plain', 'bad id');
    return getApps(function (err, apps) {
      if (err) return reply(res, 500, 'text/plain', String(err).slice(0, 200));
      var app = apps.filter(function (a) { return a.id === id; })[0];
      if (!app) return reply(res, 404, 'text/plain', 'no app');
      var name = app.icon.replace(/^\$/, '');
      var file = path.join(app.folder, name);
      if (!fs.existsSync(file)) {
        var alt = ['icon.png', 'largeIcon.png', 'icon_large.png'].map(function (n) { return path.join(app.folder, n); });
        file = alt.filter(function (f) { return fs.existsSync(f); })[0];
      }
      if (!file) return reply(res, 404, 'text/plain', 'no icon');
      fs.readFile(file, function (e, buf) {
        if (e) return reply(res, 500, 'text/plain', 'read error');
        var type = /\.jpe?g$/i.test(file) ? 'image/jpeg' : 'image/png';
        res.writeHead(200, { 'Content-Type': type, 'Cache-Control': 'max-age=3600' });
        res.end(buf);
      });
    });
  }

  if (q.pathname === '/nav') {
    return luna('luna://com.webos.service.connectionmanager/getStatus', function (st) {
      var out = { online: false, type: 'none', ssid: '', ip: '' };
      if (st && st.returnValue) {
        var wifi = st.wifi || {};
        var wired = st.wired || {};
        if (wifi.state === 'connected') {
          out.online = true; out.type = 'wifi';
          out.ssid = wifi.ssid || wifi.profileName || '';
          out.ip = wifi.ipAddress || '';
        } else if (wired.state === 'connected' || wired.plugged) {
          out.online = true; out.type = 'wired';
          out.ip = wired.ipAddress || '';
        }
      }
      json(res, out);
    });
  }

  if (q.pathname === '/stats') {
    var out = { cpu: 0, memFreeMb: 0, memTotalMb: 0, diskFreeGb: 0 };
    try {
      var st1 = fs.readFileSync('/proc/stat', 'utf8').split('\n')[0].split(/\s+/).slice(1).map(Number);
      var idle1 = st1[3] + (st1[4] || 0);
      var total1 = st1.reduce(function (a, b) { return a + b; }, 0);
      setTimeout(function () {
        var st2 = fs.readFileSync('/proc/stat', 'utf8').split('\n')[0].split(/\s+/).slice(1).map(Number);
        var idle2 = st2[3] + (st2[4] || 0);
        var total2 = st2.reduce(function (a, b) { return a + b; }, 0);
        var dt = total2 - total1;
        out.cpu = dt > 0 ? Math.round(100 * (1 - (idle2 - idle1) / dt)) : 0;
        var mi = fs.readFileSync('/proc/meminfo', 'utf8');
        var mt = /MemTotal:\s+(\d+)/.exec(mi);
        var mf = /MemAvailable:\s+(\d+)/.exec(mi) || /MemFree:\s+(\d+)/.exec(mi);
        if (mt) out.memTotalMb = Math.round(parseInt(mt[1], 10) / 1024);
        if (mf) out.memFreeMb = Math.round(parseInt(mf[1], 10) / 1024);
        execFile('df', ['-k', '/var/luna/preferences'], { timeout: 3000 }, function (e2, so) {
          if (!e2) {
            var line = String(so).trim().split('\n')[1] || '';
            var parts = line.split(/\s+/);
            if (parts.length >= 4) out.diskFreeGb = Math.round(parseInt(parts[3], 10) / 1048576 * 10) / 10;
          }
          json(res, out);
        });
      }, 60);
    } catch (e) {
      json(res, out);
    }
    return;
  }

  if (q.pathname === '/key') {
    fs.appendFileSync('/tmp/keys.log', String(q.query.c) + '\n');
    return reply(res, 200, 'text/plain', 'ok');
  }

  if (q.pathname === '/inputs') {
    return luna('luna://com.webos.service.eim/getAllInputStatus', function (st) {
      var out = [];
      if (st && st.returnValue && st.devices) {
        st.devices.forEach(function (d) {
          if (!d || !d.appId) return;
          if (/^HDMI_/.test(d.id) || /^AV_|^COMP_/.test(d.id)) {
            var cec = '';
            if (d.subList && d.subList.length) {
              var sd = d.subList[0];
              cec = sd.labelName || sd.serviceName || sd.brandName || '';
            }
            out.push({ id: d.id, label: d.label, connected: !!d.connected, appId: d.appId, cec: cec, port: d.port });
          }
        });
        out.sort(function (a, b) { return (a.port || 0) - (b.port || 0); });
      }
      json(res, out);
    });
  }

  if (q.pathname === '/config') {
    if (req.method === 'POST') {
      var body = '';
      req.on('data', function (c) { body += c; });
      req.on('end', function () {
        try {
          var inc = JSON.parse(body);
          var cur = readConfig();
          if (Array.isArray(inc.dock)) cur.dock = inc.dock;
          if (Array.isArray(inc.hide)) cur.hide = inc.hide;
          if (Array.isArray(inc.order)) cur.order = inc.order;
          if (inc.columns) cur.columns = inc.columns;
          fs.writeFileSync(CONFIG, JSON.stringify(cur, null, 2));
          cache.at = 0;
          json(res, { ok: true, config: cur });
        } catch (e) {
          reply(res, 400, 'text/plain', 'bad json');
        }
      });
      return;
    }
    return json(res, readConfig());
  }

  if (q.pathname === '/launch') {
    if (!ID_RE.test(id)) return reply(res, 400, 'text/plain', 'bad id');
    return execFile('/bin/sh', [HELPER, id], { timeout: 6000 }, function (err, stdout, stderr) {
      if (err) return reply(res, 500, 'text/plain', 'exec: ' + String(stderr || err.message).slice(0, 120));
      reply(res, 200, 'text/plain', String(stdout).slice(0, 120));
    });
  }

  reply(res, 404, 'text/plain', 'not found');
}).listen(PORT, '127.0.0.1', function () {
  console.log('home bridge on 127.0.0.1:' + PORT);
});
