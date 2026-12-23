"""Serve only isolated frontend test files. Stop with Ctrl+C."""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import tempfile
import shutil

ROOT = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp)
    shutil.copytree(ROOT / "static", path / "static")
    html = (ROOT / "app/templates/index.html").read_text(encoding="utf-8")
    fixture = (ROOT / "tests/browser.js").read_text(encoding="utf-8")
    html = html.replace("{{ assets }}", "./static").replace("</body>", "<script>"+fixture+"</script></body>")
    (path / "test.html").write_text(html, encoding="utf-8")
    (path / "index.html").write_text("""<!doctype html><meta charset="utf-8">
<title>TaskFlow UI test</title>
<h1>TaskFlow UI test</h1>
<script>
for (const width of [390,1280]) {
  const title = document.createElement('h2');
  const frame = document.createElement('iframe');
  frame.width = width;
  frame.height = 900;
  frame.style.border = 'none';
  frame.src = 'test.html';
  title.textContent = width + ' px: running';
  document.body.append(title,frame);
  let attempts = 0;
  const poll = setInterval(() => {
    const outcome = frame.contentDocument?.body?.dataset.result;
    if (outcome || ++attempts > 150) {
      clearInterval(poll);
      title.textContent = width + ' px: ' + (outcome || 'timeout');
      title.style.color = outcome === 'pass' ? 'green' : 'red';
    }
  },100);
}
</script>""", encoding="utf-8")
    handler = partial(SimpleHTTPRequestHandler, directory=tmp)
    with ThreadingHTTPServer(("127.0.0.1", 8722), handler) as server:
        print("Open http://127.0.0.1:8722/ then press Ctrl+C to stop", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass
