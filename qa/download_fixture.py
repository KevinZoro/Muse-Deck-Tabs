from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
import sys
class Handler(BaseHTTPRequestHandler):
    def log_message(self,*args): pass
    def do_GET(self):
        if self.path == '/attachment':
            self.send_response(200)
            self.send_header('Content-Type','text/plain; charset=utf-8')
            self.send_header('Content-Disposition','attachment; filename="fixture.txt"')
            content=b'local attachment fixture'
        else:
            self.send_response(200)
            self.send_header('Content-Type','text/html; charset=utf-8')
            content=b'''<!doctype html><title>Download QA fixture</title><a id="file" download="fixture.txt" href="/attachment">Download</a><script>
            function blobDownload(){let link=document.createElement('a');link.href=URL.createObjectURL(new Blob(['local blob fixture'],{type:'text/plain'}));link.download='fixture.txt';document.body.appendChild(link);link.click();link.remove();}
            </script><button onclick="blobDownload()">Save blob</button>'''
        self.send_header('Content-Length',str(len(content)));self.end_headers();self.wfile.write(content)
server=ThreadingHTTPServer(('127.0.0.1',0),Handler)
open(sys.argv[1],'w').write(str(server.server_port))
server.serve_forever()
