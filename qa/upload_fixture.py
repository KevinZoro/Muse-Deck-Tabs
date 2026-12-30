from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
import json
import sys

PAGE = b'''<!doctype html>
<title>Upload QA fixture</title>
<input id="single" type="file">
<input id="multi" type="file" multiple>
<input id="dir" type="file" webkitdirectory>
<button id="openPopup" onclick="window.open('/popup')">Popup</button>
<script>
window.lastEvent = '';
window.changeCount = 0;
async function handle(id, files) {
  window.changeCount += 1;
  const payload = [];
  for (const file of files) {
    payload.push({
      name: file.name,
      relativePath: file.webkitRelativePath || '',
      text: await file.text()
    });
  }
  const resp = await fetch('/upload', {
    method: 'POST',
    headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({id, files: payload})
  });
  window.lastEvent = await resp.text();
}
for (const id of ['single', 'multi', 'dir']) {
  const el = document.getElementById(id);
  el.addEventListener('change', () => handle(id, el.files));
}
</script>'''

POPUP = b'''<!doctype html>
<title>Upload QA popup</title>
<input id="popupFile" type="file">
<button id="openPopup" onclick="window.open('/popup')">Popup</button>
<script>
window.lastEvent = '';
document.getElementById('popupFile').addEventListener('change', async (e) => {
  const files = [];
  for (const file of e.target.files) {
    files.push({name: file.name, text: await file.text()});
  }
  const resp = await fetch('/upload', {
    method: 'POST',
    headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({id: 'popupFile', files})
  });
  window.lastEvent = await resp.text();
});
</script>'''

class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args): pass
    def do_GET(self):
        content = POPUP if self.path == '/popup' else PAGE
        self.send_response(200)
        self.send_header('Content-Type', 'text/html; charset=utf-8')
        self.send_header('Content-Length', str(len(content)))
        self.end_headers()
        self.wfile.write(content)
    def do_POST(self):
        length = int(self.headers.get('Content-Length', '0'))
        data = json.loads(self.rfile.read(length).decode('utf-8'))
        summary = json.dumps(data, ensure_ascii=False, sort_keys=True).encode('utf-8')
        self.send_response(200)
        self.send_header('Content-Type', 'application/json; charset=utf-8')
        self.send_header('Content-Length', str(len(summary)))
        self.end_headers()
        self.wfile.write(summary)

server = ThreadingHTTPServer(('127.0.0.1', 0), Handler)
open(sys.argv[1], 'w').write(str(server.server_port))
server.serve_forever()
