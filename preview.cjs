const http = require('node:http');
const {readFileSync} = require('node:fs');
const {join} = require('node:path');

const docsDir = join(__dirname, 'docs');
const files = {
  '/': ['index.html', 'text/html; charset=utf-8'],
  '/index.html': ['index.html', 'text/html; charset=utf-8'],
  '/styles.css': ['styles.css', 'text/css; charset=utf-8'],
  '/app.js': ['app.js', 'text/javascript; charset=utf-8'],
};
const port = Number(process.env.PORT || 8080);

http.createServer((req, res) => {
  const entry = files[new URL(req.url, 'http://localhost').pathname];
  if (!entry) return res.writeHead(404).end();
  res.writeHead(200, {'Content-Type': entry[1], 'Cache-Control': 'no-store'});
  res.end(readFileSync(join(docsDir, entry[0])));
}).listen(port, '127.0.0.1', () => console.log('http://127.0.0.1:' + port));
