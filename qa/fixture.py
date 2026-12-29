#!/usr/bin/env python3
# Only a loopback fixture with synthetic identifiers, no real account data.
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from urllib.parse import urlsplit, parse_qs
import json,sys
class Handler(BaseHTTPRequestHandler):
    def log_message(self,*args): pass
    def do_GET(self):
        p=urlsplit(self.path)
        if p.path == '/drop':
            self.close_connection = True
            return
        slot=parse_qs(p.query).get('slot',[''])[0]
        self.send_response(200)
        self.send_header('Content-Type','text/html; charset=utf-8')
        self.send_header('Cache-Control','no-store')
        if p.path=='/set' and slot in '12345678' and len(slot)==1:
            self.send_header('Set-Cookie','qa_slot='+slot+'; Path=/; Max-Age=1800; SameSite=Lax')
            script='localStorage.setItem("qa_slot",'+json.dumps(slot)+');'
            title='Fixture set '+slot
        else:
            title='Fixture read';script=''
        self.end_headers()
        self.wfile.write(('<!doctype html><html><title>'+title+'</title><body><h1>Local test fixture</h1><script>'+script+'</script></body></html>').encode())
server=ThreadingHTTPServer(('127.0.0.1',0),Handler)
open(sys.argv[1],'w').write(str(server.server_port))
server.serve_forever()
