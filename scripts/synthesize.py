"""Render reproducible reference clips with macOS offline voices. No microphone."""
import concurrent.futures, pathlib, subprocess, sys
root = pathlib.Path(__file__).resolve().parents[1]
voice = sys.argv[1] if len(sys.argv)>1 else 'Samantha'
dest = root/'.bench'/voice
dest.mkdir(exist_ok=True,parents=True)
def write(row):
    phrase = row.split('\t')[0]
    out = dest/(phrase+'.wav')
    if not out.exists():
        subprocess.run(['say','-v',voice,'-r','165','-o',str(out),'--data-format=LEI16@16000',phrase],check=True)
rows = (root/'Benchmarks/commands.tsv').read_text().splitlines()
with concurrent.futures.ThreadPoolExecutor(3) as pool:
    list(pool.map(write,rows))
print(len(rows),voice)
