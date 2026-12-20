#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
dest="$HOME/Library/Application Support/WhisperMouse"
mkdir -p "$dest/venus"
uv venv --allow-existing --python 3.12 "$dest/vision"
uv pip install --python "$dest/vision/bin/python" 'mlx-vlm==0.8.5'
"$dest/vision/bin/python" - "$dest/venus" <<'PY'
import hashlib, json, pathlib, sys, subprocess, urllib.request
revision = '95e3994ac9d74fe047cf44c072f6569db62856e7'
repo = 'mlx-community/UI-Venus-1.5-2B-6bit'
metadata = json.load(urllib.request.urlopen('https://huggingface.co/api/models/'+repo+'/revision/'+revision+'?blobs=true'))
assert metadata['sha'] == revision
for item in metadata['siblings']:
    name = item['rfilename']
    if '/' in name or not name.endswith(('.safetensors','.json','.jinja')): continue
    final = pathlib.Path(sys.argv[1])/name
    def valid(p):
        if not p.is_file() or p.stat().st_size != item['size']: return False
        if 'lfs' in item:
            with p.open('rb') as f: return hashlib.file_digest(f,'sha256').hexdigest() == item['lfs']['sha256']
        return hashlib.sha1(f"blob {item['size']}\0".encode()+p.read_bytes()).hexdigest()==item['blobId']
    if valid(final): continue
    tmp = final.with_suffix('.part')
    subprocess.run(['curl','-fsSL','--retry','3','https://huggingface.co/'+repo+'/resolve/'+revision+'/'+name,'-o',str(tmp)],check=True)
    if not valid(tmp): raise ValueError(name)
    tmp.replace(final)
    print(name,flush=True)
PY
